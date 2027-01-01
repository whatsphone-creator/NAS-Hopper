using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

namespace RcloneDrives {
    // Keep WinForms focus, keyboard navigation, click handling and accessible menu roles.
    public sealed class GraphiteMenu : ContextMenuStrip {
        readonly float scale;
        readonly int standardWidth;
        readonly bool language;
        readonly Color text, muted, surface, selected, line, mint;
        readonly Font captionFont;
        readonly bool highContrast = SystemInformation.HighContrast;

        internal int Px(float n) { return (int)Math.Round(scale*n); }

        public GraphiteMenu(float dpiScale, Font font, bool languageMenu, Color background,
            Color foreground, Color secondary, Color hover, Color border, Color accent) {
            scale = dpiScale;
            language = languageMenu;
            standardWidth = Px(language ? 124 : 260);
            text = foreground; muted = secondary; surface = background;
            selected = hover; line = border; mint = accent;
            Font = font;
            captionFont = new Font(font.FontFamily, 9, FontStyle.Regular);
            ShowItemToolTips = false;
            if (highContrast) return;
            Renderer = new PanelRenderer(this);
            BackColor = surface;
            ForeColor = text;
            ShowImageMargin = false;
            ShowCheckMargin = false;
            Padding = new Padding(Px(5),Px(6),Px(5),Px(6));
            MinimumSize = new Size(standardWidth, 0);
        }

        public ToolStripMenuItem AddAction(string id, string label, string hint) {
            MenuEntry entry = new MenuEntry(this, id, label, hint);
            Items.Add(entry);
            return entry;
        }

        public void Divide() {
            var separator = new ToolStripSeparator();
            if (!highContrast) {
                separator.AutoSize = false;
                separator.Size = new Size(standardWidth - Padding.Horizontal, Px(11));
                separator.Margin = Padding.Empty;
            }
            Items.Add(separator);
        }

        public void ResetItems() {
            while (Items.Count > 0) Items[Items.Count-1].Dispose();
        }

        protected override void Dispose(bool disposing) {
            if (disposing && captionFont != null) captionFont.Dispose();
            base.Dispose(disposing);
        }

        static GraphicsPath RoundBox(RectangleF r, float radius) {
            float d = radius*2;
            var p = new GraphicsPath();
            p.AddArc(r.Left,r.Top,d,d,180,90);
            p.AddArc(r.Right-d,r.Top,d,d,270,90);
            p.AddArc(r.Right-d,r.Bottom-d,d,d,0,90);
            p.AddArc(r.Left,r.Bottom-d,d,d,90,90);
            p.CloseFigure();
            return p;
        }

        protected override void OnSizeChanged(EventArgs e) {
            base.OnSizeChanged(e);
            if (scale <= 0 || highContrast || Width < Px(22) || Height < Px(22)) return;
            using (var path=RoundBox(new RectangleF(0,0,Width,Height),Px(10)))
                Region = new Region(path);
        }

        sealed class PanelRenderer : ToolStripRenderer {
            readonly GraphiteMenu menu;
            public PanelRenderer(GraphiteMenu owner) { menu=owner; }
            protected override void OnRenderToolStripBackground(ToolStripRenderEventArgs e) {
                e.Graphics.Clear(menu.surface);
            }
            protected override void OnRenderToolStripBorder(ToolStripRenderEventArgs e) {
                if (e.ToolStrip.Width < 22 || e.ToolStrip.Height < 22) return;
                float penWidth = Math.Max(1, menu.scale * .85f);
                var size = e.ToolStrip.Size;
                var rect = new RectangleF(penWidth/2,penWidth/2,size.Width-penWidth,size.Height-penWidth);
                var state = e.Graphics.Save();
                e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
                using(var border = new Pen(menu.line, penWidth))
                using(var shape = RoundBox(rect,menu.Px(10))) e.Graphics.DrawPath(border,shape);
                e.Graphics.Restore(state);
            }
            protected override void OnRenderSeparator(ToolStripSeparatorRenderEventArgs e) {
                int mid = e.Item.Height/2;
                using(var pen = new Pen(menu.line,Math.Max(1,menu.scale*.7f)))
                    e.Graphics.DrawLine(pen,menu.Px(9),mid,e.Item.Width-menu.Px(9),mid);
            }
        }

        sealed class MenuEntry : ToolStripMenuItem {
            readonly GraphiteMenu menu;
            readonly string action, label, hint;
            readonly int topSpace, bottomSpace;
            readonly bool toggle;
            public MenuEntry(GraphiteMenu host,string id,string title,string subtext) {
                menu=host; action=id; label=title; hint=subtext ?? "";
                Text = label.Replace("&","&&");
                AccessibleName=label;
                AccessibleDescription=hint;
                Name=id;
                toggle = id=="Startup" || id=="Daily";
                if (toggle) AccessibleRole = AccessibleRole.CheckButton;
                topSpace = host.Items.Count==0 ? host.Px(5) : 0;
                bottomSpace = id=="Exit" || id=="Lang2" ? host.Px(5) : 0;
                if (host.highContrast) {
                    if (hint.Length != 0) Text += " ("+hint+")";
                    return;
                }
                AutoSize=false;
                Margin=Padding.Empty;
                Padding=Padding.Empty;
                Size=new Size(host.standardWidth-host.Padding.Horizontal,host.Px(hint.Length==0 ? 36 : 54)+topSpace+bottomSpace);
                if (id=="Open") { ToolTipText=label; }
            }

            protected override void OnPaint(PaintEventArgs e) {
                if (menu.highContrast) { base.OnPaint(e); return; }
                Graphics g=e.Graphics;
                var state=g.Save();
                try {
                    g.SmoothingMode=SmoothingMode.AntiAlias;
                    var bounds=new Rectangle(0,0,Width,Height);
                    using(var brush = new SolidBrush(menu.surface)) g.FillRectangle(brush,bounds);
                    bool hot = Selected && Enabled;
                    if (hot || Pressed) {
                        using(var fill=new SolidBrush(menu.selected))
                        using(var box=RoundBox(Rectangle.FromLTRB(menu.Px(5),topSpace+1,
                            menu.Width-menu.Px(5),Height-bottomSpace-1),menu.Px(6))) g.FillPath(fill,box);
                    }
                    int left=menu.Px(menu.language?12:40);
                    int right=menu.Px(toggle?45:menu.language?31:10);
                    int w=Width-left-right;
                    int bodyHeight=Height-topSpace-bottomSpace;
                    int mid=topSpace+bodyHeight/2;
                    Color foreground=Enabled?menu.text:menu.muted;
                    if (!menu.language)
                        Symbol(g,action,menu.Px(21),mid,menu.scale,hot?menu.text:menu.muted);
                    if (toggle){
                        var track = new Rectangle(menu.Width-menu.Px(43),mid-menu.Px(8),menu.Px(28),menu.Px(16));
                        Color trackColor=Checked && Enabled?menu.mint:Color.FromArgb(93,103,116);
                        using(var paint=new SolidBrush(trackColor))
                        using(var pill=RoundBox(track,track.Height/2f)) g.FillPath(paint,pill);
                        int center=Checked?track.Right-menu.Px(8):track.Left+menu.Px(8);
                        using(var knob=new SolidBrush(Checked?menu.surface:menu.text))
                            g.FillEllipse(knob,center-menu.Px(5),mid-menu.Px(5),menu.Px(10),menu.Px(10));
                    }else if (Checked)
                        Symbol(g,"Tick",menu.Width-menu.Px(20),mid,menu.scale,menu.mint);
                    const TextFormatFlags flags=TextFormatFlags.Left|TextFormatFlags.NoPrefix|
                        TextFormatFlags.SingleLine|TextFormatFlags.VerticalCenter|
                        TextFormatFlags.EndEllipsis|TextFormatFlags.NoPadding;
                    Rectangle main = new Rectangle(left,topSpace,w,bodyHeight);
                    if (hint.Length>0) {
                        main.Y=menu.Px(5); main.Height=menu.Px(23);
                        TextRenderer.DrawText(g,hint,menu.captionFont,
                            new Rectangle(left,menu.Px(27),w,menu.Px(20)),menu.muted,flags);
                    }
                    TextRenderer.DrawText(g,label,menu.Font,main,foreground,flags);
                } finally { g.Restore(state); }
            }
        }

        // Coordinates in a 20 x 20 logical grid. Use strokes instead of font glyphs.
        static void Symbol(Graphics g,string id,int cx,int cy,float scale,Color color) {
            var state=g.Save();
            g.TranslateTransform(cx,cy);
            g.ScaleTransform(scale,scale);
            using(var p=new Pen(color,id=="Tick" ? 2f : 1.5f)){
                p.StartCap=LineCap.Round;p.EndCap=LineCap.Round;p.LineJoin=LineJoin.Round;
                switch(id){
                    case "Tick":
                        Stroke(g,p,-5,0,-1,4,6,-4);break;
                    case "StartAll":
                        g.DrawArc(p,-6,-6,12,12,-48,276);
                        g.DrawLine(p,0,-8,0,-1);break;
                    case "StopAll":
                        Stroke(g,p,-7,2,0,-6,7,2,-7,2);
                        g.DrawLine(p,-7,6,7,6);break;
                    case "Export":case "Import":
                        int dir=id=="Export"?-1:1;
                        g.DrawLine(p,0,-6,0,2);
                        Stroke(g,p,-4,-2,0,-2+4*dir,4,-2);
                        Stroke(g,p,-7,2,-7,6,7,6,7,2);break;
                    case "Updates":
                        g.DrawArc(p,-6,-6,12,12,-40,296);
                        Stroke(g,p,6,-7,6,-3,2,-3);break;
                    case "Startup":
                        using(var panes = new SolidBrush(color)){
                            for(int x=-7;x<=1;x+=8)
                                for(int y=-7;y<=1;y+=8) g.FillRectangle(panes,x,y,6,6);
                        }
                        break;
                    case "Daily":
                        using(var r=RoundBox(new RectangleF(-7,-6,14,13),2))g.DrawPath(p,r);
                        g.DrawLine(p,-7,-2,7,-2);g.DrawLine(p,-3,-8,-3,-5);g.DrawLine(p,3,-8,3,-5);
                        Stroke(g,p,-3,2,-1,4,3,0);break;
                    case "Exit":
                        Stroke(g,p,-1,-7,-7,-7,-7,7,-1,7);
                        g.DrawLine(p,-3,0,7,0);Stroke(g,p,3,-4,7,0,3,4);break;
                    case "Show":
                        using(var r=RoundBox(new RectangleF(-8,-6,16,12),2))g.DrawPath(p,r);
                        g.DrawLine(p,-8,-2,8,-2);break;
                    case "Open":
                        Stroke(g,p,-8,1,-5,-6,5,-6,8,1);
                        using(var r=RoundBox(new RectangleF(-8,0,16,6),2))g.DrawPath(p,r);
                        g.DrawLine(p,4,3,5,3);break;
                }
            }
            g.Restore(state);
        }
        static void Stroke(Graphics g,Pen pen,params int[] points) {
            Point[] path=new Point[points.Length/2];
            for(int i=0;i<path.Length;i++)path[i]=new Point(points[2*i],points[2*i+1]);
            g.DrawLines(pen,path);
        }
        public static void DrawChevron(Graphics g,Control button,float scale,bool open,Color color) {
            var state=g.Save();
            g.SmoothingMode=SmoothingMode.AntiAlias;
            g.TranslateTransform(button.Width-17*scale,button.Height/2f);
            g.ScaleTransform(scale,open?-scale:scale);
            using(var p=new Pen(color,1.6f)){
                p.StartCap=LineCap.Round;p.EndCap=LineCap.Round;p.LineJoin=LineJoin.Round;
                Stroke(g,p,-4,-2,0,2,4,-2);
            }
            g.Restore(state);
        }
    }
}


