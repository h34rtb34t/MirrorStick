# longio.ps1 - file operations that work with paths longer than 260 characters.
# Plain .NET in Windows PowerShell 5.1 cannot open such paths, so every file operation of the sync goes through
# the Windows API with the long-path prefix. The C# below is compiled once per session with Add-Type.

$script:MSLongIOSource = @'
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Runtime.InteropServices;

public class MSScanResult {
    public Dictionary<string, long[]> Files = new Dictionary<string, long[]>(StringComparer.OrdinalIgnoreCase);
    public HashSet<string> Dirs = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
    public List<string> Errors = new List<string>();
    public List<string> ErrDirs = new List<string>();
}

public static class MSLongIO {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct WIN32_FIND_DATA {
        public uint dwFileAttributes;
        public System.Runtime.InteropServices.ComTypes.FILETIME ftCreationTime, ftLastAccessTime, ftLastWriteTime;
        public uint nFileSizeHigh, nFileSizeLow, dwReserved0, dwReserved1;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string cFileName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 14)] public string cAlternateFileName;
    }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr FindFirstFileExW(string name, int infoLevel, out WIN32_FIND_DATA data, int searchOp, IntPtr filter, int flags);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool FindNextFileW(IntPtr h, out WIN32_FIND_DATA data);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool FindClose(IntPtr h);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CopyFileW(string src, string dst, bool failIfExists);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool MoveFileExW(string src, string dst, int flags);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool DeleteFileW(string path);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CreateDirectoryW(string path, IntPtr sec);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool RemoveDirectoryW(string path);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool SetFileAttributesW(string path, uint attr);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern uint GetFileAttributesW(string path);

    const uint INVALID = 0xFFFFFFFF;
    static readonly IntPtr BAD = new IntPtr(-1);

    public static string LP(string p) {
        if (p.StartsWith(@"\\?\")) return p;
        if (p.StartsWith(@"\\")) return @"\\?\UNC\" + p.Substring(2);
        return @"\\?\" + p;
    }
    public static string Msg(int code) { return new Win32Exception(code).Message + " (error " + code + ")"; }

    public static MSScanResult Scan(string root) {
        MSScanResult r = new MSScanResult();
        int len = root.Length;
        Stack<string> stack = new Stack<string>();
        stack.Push(root);
        while (stack.Count > 0) {
            string d = stack.Pop();
            WIN32_FIND_DATA f;
            IntPtr h = FindFirstFileExW(LP(d) + @"\*", 1, out f, 0, IntPtr.Zero, 2);
            if (h == BAD) {
                int e = Marshal.GetLastWin32Error();
                if (d == root && (e == 2 || e == 3)) continue;   // top folder does not exist yet: empty
                r.Errors.Add(d + " : " + Msg(e));
                r.ErrDirs.Add(d.Substring(len));
                continue;
            }
            do {
                string n = f.cFileName;
                if (n == "." || n == "..") continue;
                string full = d + @"\" + n;
                if ((f.dwFileAttributes & 0x10) != 0) {
                    if ((f.dwFileAttributes & 0x400) != 0) continue;   // junction / symlink: not followed
                    r.Dirs.Add(full.Substring(len));
                    stack.Push(full);
                } else {
                    long size = ((long)f.nFileSizeHigh << 32) | f.nFileSizeLow;
                    long ft = ((long)(uint)f.ftLastWriteTime.dwHighDateTime << 32) | (uint)f.ftLastWriteTime.dwLowDateTime;
                    r.Files[full.Substring(len)] = new long[] { size, new DateTime(1601, 1, 1, 0, 0, 0, DateTimeKind.Utc).Ticks + ft };
                }
            } while (FindNextFileW(h, out f));
            FindClose(h);
        }
        return r;
    }
    public static int Copy(string s, string d) { return CopyFileW(LP(s), LP(d), false) ? 0 : Marshal.GetLastWin32Error(); }
    public static int Move(string s, string d) { return MoveFileExW(LP(s), LP(d), 3) ? 0 : Marshal.GetLastWin32Error(); }
    public static int Delete(string p) { return DeleteFileW(LP(p)) ? 0 : Marshal.GetLastWin32Error(); }
    public static int ForceDelete(string p) {
        uint a = GetFileAttributesW(LP(p));
        if (a == INVALID) return 0;                                  // already gone
        if ((a & 0x10) != 0) return 0;                               // a folder: not ours to delete here
        SetFileAttributesW(LP(p), 0x80);
        return DeleteFileW(LP(p)) ? 0 : Marshal.GetLastWin32Error();
    }
    public static bool FileExists(string p) { uint a = GetFileAttributesW(LP(p)); return a != INVALID && (a & 0x10) == 0; }
    public static bool DirExists(string p) { uint a = GetFileAttributesW(LP(p)); return a != INVALID && (a & 0x10) != 0; }
    public static int MkDirs(string p) {
        string lp = LP(p);
        if (DirExists(p)) return 0;
        int start = lp.StartsWith(@"\\?\UNC\") ? lp.IndexOf('\\', 8 + lp.Substring(8).IndexOf('\\') + 1) : 6;   // after \\?\C:
        if (start < 6) start = 6;
        int i = start;
        while (i < lp.Length) {
            int j = lp.IndexOf('\\', i + 1);
            string part = j < 0 ? lp : lp.Substring(0, j);
            if (GetFileAttributesW(part) == INVALID) {
                if (!CreateDirectoryW(part, IntPtr.Zero)) { int e = Marshal.GetLastWin32Error(); if (e != 183) return e; }
            }
            if (j < 0) break;
            i = j;
        }
        return 0;
    }
    public static int RmDir(string p) { return RemoveDirectoryW(LP(p)) ? 0 : Marshal.GetLastWin32Error(); }
    public static bool DirEmpty(string p) {
        WIN32_FIND_DATA f;
        IntPtr h = FindFirstFileExW(LP(p) + @"\*", 1, out f, 0, IntPtr.Zero, 0);
        if (h == BAD) return false;
        bool empty = true;
        do { if (f.cFileName != "." && f.cFileName != "..") { empty = false; break; } } while (FindNextFileW(h, out f));
        FindClose(h);
        return empty;
    }
}
'@

function Initialize-MSLongIO {
    if (-not ('MSLongIO' -as [type])) { Add-Type -TypeDefinition $script:MSLongIOSource -Language CSharp -ErrorAction Stop }
}
