using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;

namespace RcloneDrives {
    public static class TaskbarIdentity {
        public const string Id = "RcloneDrives.App";
        private static readonly Guid Group = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3");

        [StructLayout(LayoutKind.Sequential, Pack = 4)]
        struct Key {
            public Guid group;
            public uint id;
            public Key(uint id) { this.group = Group; this.id = id; }
        }

        [StructLayout(LayoutKind.Explicit, Size = 24)]
        struct Value {
            [FieldOffset(0)] public ushort kind;
            [FieldOffset(8)] public IntPtr ptr;
        }

        [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IPropertyStore {
            void GetCount(out uint count);
            void GetAt(uint i, out Key key);
            void GetValue(ref Key key, out Value value);
            void SetValue(ref Key key, [In] ref Value value);
            void Commit();
        }

        [DllImport("shell32.dll", PreserveSig=false)]
        static extern void SHGetPropertyStoreForWindow(IntPtr hwnd, ref Guid iid,
            [MarshalAs(UnmanagedType.Interface)] out IPropertyStore store);
        [DllImport("ole32.dll")] static extern int PropVariantClear(ref Value v);
        [DllImport("shell32.dll", CharSet=CharSet.Unicode)]
        static extern void SHChangeNotify(uint eventId, uint flags, [MarshalAs(UnmanagedType.LPWStr)] string item, IntPtr unused);

        static IPropertyStore ForWindow(IntPtr hwnd) {
            if (hwnd == IntPtr.Zero) throw new ArgumentException("Window has no handle.");
            Guid iid = typeof(IPropertyStore).GUID;
            IPropertyStore store;
            SHGetPropertyStoreForWindow(hwnd, ref iid, out store);
            return store;
        }
        static void Set(IPropertyStore s, uint id, string text) {
            Key key = new Key(id);
            Value value = new Value();
            if (text != null) {
                value.kind = 31; // VT_LPWSTR
                value.ptr = Marshal.StringToCoTaskMemUni(text);
            }
            try { s.SetValue(ref key, ref value); }
            finally { PropVariantClear(ref value); }
        }
        static string Read(IPropertyStore s, uint id) {
            Key key = new Key(id);
            Value value;
            s.GetValue(ref key, out value);
            try { return value.kind == 31 ? Marshal.PtrToStringUni(value.ptr) : ""; }
            finally { PropVariantClear(ref value); }
        }
        public static string[] ReadWindow(IntPtr hwnd) {
            IPropertyStore store = ForWindow(hwnd);
            try { return new string[] { Read(store,5), Read(store,2), Read(store,3), Read(store,4) }; }
            finally { Marshal.ReleaseComObject(store); }
        }
        public static void Configure(IntPtr hwnd, string folder, string title) {
            string launcher = Path.Combine(folder,"RcloneDrivesLauncher.exe");
            string icon = Path.Combine(folder,"NASHopper.ico");
            if (!File.Exists(launcher) || !File.Exists(icon)) throw new FileNotFoundException("Rclone shortcut assets missing.");
            string command = "\"" + launcher + "\"";
            IPropertyStore store = ForWindow(hwnd);
            try {
                // Publish all relaunch properties before the ID triggers the shell refresh.
                Set(store, 2, command);
                Set(store, 3, icon + ",0");
                Set(store, 4, title);
                Set(store, 5, Id);
                if (Read(store,5)!=Id || Read(store,2)!=command || Read(store,3)!=icon+",0" || Read(store,4)!=title)
                    throw new InvalidOperationException("Rclone window did not retain the requested taskbar identity.");
            } finally { Marshal.ReleaseComObject(store); }
        }
        public static void Clear(IntPtr hwnd) {
            IPropertyStore store = ForWindow(hwnd);
            try { for (uint id = 2; id <= 5; id++) Set(store,id,null); }
            finally { Marshal.ReleaseComObject(store); }
        }
        public static void SetShortcutId(string path) {
            if (!File.Exists(path) || !path.EndsWith(".lnk",StringComparison.OrdinalIgnoreCase))
                throw new ArgumentException("An existing shortcut is required.");
            object link = Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("00021401-0000-0000-C000-000000000046")));
            try {
                IPersistFile file = (IPersistFile)link;
                file.Load(path, 2);
                IPropertyStore store = (IPropertyStore)link;
                Set(store,5,Id);
                store.Commit();
                file.Save(path,true);
            } finally { Marshal.ReleaseComObject(link); }
            SHChangeNotify(0x2000,0x1005,path,IntPtr.Zero);
        }
    }
}
