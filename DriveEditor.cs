using System;
using System.Collections;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

namespace RcloneDrives {
    // The editor owns presentation only. Saving, testing a connection and resolving
    // remote names remain in the same code path for both add and edit.
    public sealed class DriveEditor : Form {
        static readonly Color Canvas = Color.FromArgb(21,23,26);
        static readonly Color Tile = Color.FromArgb(30,33,38);
        static readonly Color Field = Color.FromArgb(21,24,29);
        static readonly Color Edge = Color.FromArgb(62,69,79);
        static readonly Color Muted = Color.FromArgb(173,183,196);
        static readonly Color White = Color.FromArgb(242,245,249);
        static readonly Color Sky = Color.FromArgb(151,200,255);
        static readonly Color Mint = Color.FromArgb(118,228,180);
        static readonly Color Hover = Color.FromArgb(46,60,77);
        static readonly Color Blue = Color.FromArgb(50,105,186);
        static readonly Color Secondary = Color.FromArgb(47,52,60);
        const TextFormatFlags Single = TextFormatFlags.NoPrefix|TextFormatFlags.VerticalCenter|
            TextFormatFlags.SingleLine|TextFormatFlags.NoPadding|TextFormatFlags.EndEllipsis;
        readonly IDictionary words;
        readonly float scale;
        readonly Font normal, small, bold, heading;
        readonly Panel body, footer, connection, drive, dav, other;
        readonly int lockedMode;
        readonly Segment[] methods = new Segment[2];
        readonly ToolTip tips = new ToolTip();
        public TextBox Server, Port, Folder, UserName, Password, LanUrl, DriveName, Subfolder;
        public ComboBox Remote, Letter;
        public CheckBox Https, AutoMount, Network;
        public Button SaveDrive, CancelEdit, RefreshList, Configure;
        public int Mode { get; private set; }
        public bool Stacked { get; private set; }
        public string SaveCaption { get; private set; }
        string L(string key) { return (string)words[key]; }
        int P(float n) { return (int)Math.Round(n*scale); }

        static GraphicsPath Round(RectangleF box,float radius) {
            float d=radius*2;
            var path=new GraphicsPath();
            path.AddArc(box.Left,box.Top,d,d,180,90);
            path.AddArc(box.Right-d,box.Top,d,d,270,90);
            path.AddArc(box.Right-d,box.Bottom-d,d,d,0,90);
            path.AddArc(box.Left,box.Bottom-d,d,d,90,90);
            path.CloseFigure();
            return path;
        }

        static void Box(Graphics g, Rectangle b, float radius, Color ink, Color outline, float width) {
            g.SmoothingMode=SmoothingMode.AntiAlias;
            float z=width/2;
            using(var path=Round(new RectangleF(b.Left+z,b.Top+z,b.Width-width,b.Height-width),radius))
            using(var brush=new SolidBrush(ink))
            using(var pen=new Pen(outline,width)) {
                g.FillPath(brush,path);
                g.DrawPath(pen,path);
            }
        }

        sealed class BufferedPanel : Panel {
            public BufferedPanel(){DoubleBuffered=true;ResizeRedraw=true;}
        }

        T Place<T>(Control parent,T widget,int x,int y,int w,int h) where T:Control {
            widget.SetBounds(P(x),P(y),P(w),P(h));
            widget.TabIndex=parent.Controls.Count;
            parent.Controls.Add(widget);
            return widget;
        }

        Label Caption(Control parent,string text,int x,int y,int w,int h,Font font,Color color){
            Label result = new Label {Text=text,Font=font,ForeColor=color,UseMnemonic=false,
                TextAlign=ContentAlignment.MiddleLeft,AutoEllipsis=true,BackColor=parent.BackColor};
            return Place(parent,result,x,y,w,h);
        }

        Panel Card(int w,bool isDrive){
            var card = new BufferedPanel {BackColor=Tile};
            card.Paint += delegate(object sender, PaintEventArgs e) {
                Graphics g=e.Graphics;
                g.Clear(Canvas);
                Box(g,card.ClientRectangle,P(12),Tile,Color.FromArgb(48,53,60),Math.Max(1,scale*.7f));
                var state=g.Save();
                g.TranslateTransform(P(30),P(30));g.ScaleTransform(scale,scale);
                using(var pen=new Pen(Sky,1.6f)){
                    pen.StartCap=pen.EndCap=LineCap.Round;
                    pen.LineJoin=LineJoin.Round;
                    if(isDrive){
                        g.DrawLines(pen,new Point[]{new Point(-9,2),new Point(-6,-6),new Point(6,-6),new Point(9,2)});
                        using(var path=Round(new RectangleF(-9,0,18,7),2))g.DrawPath(pen,path);
                        g.DrawLine(pen,4,3.5f,5,3.5f);
                    }else{
                        using(var path=Round(new RectangleF(-7,-8,14,9),2))g.DrawPath(pen,path);
                        g.DrawLine(pen,0,1,0,6);g.DrawLine(pen,-8,6,8,6);
                        using(var brush=new SolidBrush(Sky)) {
                            g.FillEllipse(brush,-9,4,4,4);g.FillEllipse(brush,5,4,4,4);
                        }
                    }
                }
                g.Restore(state);
            };
            Place(body,card,0,0,w,384);
            Caption(card,L(isDrive?"DriveGroup":"ConnectionGroup"),47,14,isDrive?w-62:145,32,heading,White);
            return card;
        }

        sealed class EditorText : TextBox {
            string hint;
            public string Hint {get{return hint;}set{hint=value;Invalidate();}}
            protected override void WndProc(ref Message m){
                base.WndProc(ref m);
                // Paint the cue in both normal and off-screen renders, including masked inputs.
                if((m.Msg!=15 && m.Msg!=792) || TextLength!=0 || String.IsNullOrEmpty(hint) || !IsHandleCreated)return;
                using(Graphics g=m.Msg==792 && m.WParam!=IntPtr.Zero ? Graphics.FromHdc(m.WParam) : CreateGraphics()){
                    TextRenderer.DrawText(g,hint,Font,ClientRectangle,Color.FromArgb(145,157,173),Single);
                }
            }
        }
        EditorText Input(Control parent,string title,int x,int y,int width,string hint,bool password){
            Caption(parent,title,x,y,width,20,normal,Muted);
            var frame=Place(parent,new BufferedPanel {BackColor=Tile},x,y+25,width,36);
            var input=new EditorText {BorderStyle=BorderStyle.None,Font=normal,BackColor=Field,
                ForeColor=White,AccessibleName=title,AccessibleDescription=hint,Hint=hint,
                UseSystemPasswordChar=password,ShortcutsEnabled=true};
            input.SetBounds(P(11),(frame.Height-input.PreferredHeight)/2,frame.Width-P(22),input.PreferredHeight);
            frame.Controls.Add(input);
            frame.Paint+=delegate(object sender,PaintEventArgs e){
                Box(e.Graphics,frame.ClientRectangle,P(6),Field,input.Focused?Sky:Edge,
                    input.Focused?Math.Max(1,scale*1.35f):Math.Max(1,scale*.8f));
            };
            frame.MouseDown+=delegate{input.Focus();};
            input.GotFocus+=delegate{frame.Invalidate();};
            input.LostFocus+=delegate{frame.Invalidate();};
            return input;
        }
        sealed class Picker : ComboBox {
            readonly float zoom;
            public string Hint;
            public Picker(float s){
                zoom=s; DropDownStyle=ComboBoxStyle.DropDownList;FlatStyle=FlatStyle.Flat;
                DrawMode=DrawMode.OwnerDrawFixed;ItemHeight=(int)Math.Round(30*s);
                IntegralHeight=false;DropDownHeight=(int)Math.Round(240*s);
                BackColor=Field;ForeColor=White;
                SetStyle(ControlStyles.UserPaint|ControlStyles.OptimizedDoubleBuffer|ControlStyles.ResizeRedraw,true);
            }
            protected override void OnGotFocus(EventArgs e){base.OnGotFocus(e);Invalidate();}
            protected override void OnLostFocus(EventArgs e){base.OnLostFocus(e);Invalidate();}
            protected override void OnDropDown(EventArgs e){base.OnDropDown(e);Invalidate();}
            protected override void OnDropDownClosed(EventArgs e){base.OnDropDownClosed(e);Invalidate();}
            protected override void OnSelectedIndexChanged(EventArgs e){base.OnSelectedIndexChanged(e);Invalidate();}
            protected override void OnPaint(PaintEventArgs e){
                Graphics g=e.Graphics;g.Clear(Tile);
                Box(g,ClientRectangle,6*zoom,Field,Focused?Sky:Edge,Math.Max(1,zoom*(Focused?1.35f:.8f)));
                var rect=new Rectangle((int)(11*zoom),0,Width-(int)(43*zoom),Height);
                TextRenderer.DrawText(g,SelectedIndex<0?Hint:GetItemText(SelectedItem),Font,rect,SelectedIndex<0?Muted:White,Single);
                GraphiteMenu.DrawChevron(g,this,zoom,DroppedDown,Muted);
            }
            protected override void OnDrawItem(DrawItemEventArgs e){
                if(e.Index<0 || e.Index>=Items.Count)return;
                bool hot=(e.State&DrawItemState.Selected)!=0;
                using(var b=new SolidBrush(hot?Hover:Field))e.Graphics.FillRectangle(b,e.Bounds);
                var rect=e.Bounds;
                rect.Inflate(-(int)(10*zoom),0);
                TextRenderer.DrawText(e.Graphics,GetItemText(Items[e.Index]),Font,rect,hot?Sky:White,Single);
            }
        }
        ComboBox SelectField(Control parent,string label,int x,int y,int w,string hint){
            Caption(parent,label,x,y,w,20,normal,Muted);
            var box=new Picker(scale){AccessibleName=label,Hint=hint,Font=normal,Cursor=Cursors.Hand};
            Place(parent,box,x,y+25,w,36);
            box.ItemHeight=Math.Max(box.Font.Height+2,P(36)-(box.Height-box.ItemHeight));
            return box;
        }
        sealed class Toggle : CheckBox {
            public float Zoom;
            public string Note;
            public Font SecondaryFont;
            public Toggle(){
                AutoSize=false;FlatStyle=FlatStyle.Flat;Cursor=Cursors.Hand;
                SetStyle(ControlStyles.UserPaint|ControlStyles.OptimizedDoubleBuffer|ControlStyles.ResizeRedraw,true);
            }
            protected override void OnPaint(PaintEventArgs e){
                Graphics g=e.Graphics;
                g.Clear(Tile);
                bool detail=!String.IsNullOrEmpty(Note);
                int tw=(int)(30*Zoom), th=(int)(16*Zoom);
                int left=Width-tw-(int)(2*Zoom);
                Rectangle rail=new Rectangle(left,(Height-th)/2,tw,th);
                g.SmoothingMode=SmoothingMode.AntiAlias;
                using(var path=Round(rail,th/2f))
                using(var brush=new SolidBrush(Checked?Mint:Color.FromArgb(94,105,120)))g.FillPath(brush,path);
                int side=(int)(10*Zoom), center=Checked?rail.Right-th/2:left+th/2;
                using(var brush=new SolidBrush(Checked?Tile:White))g.FillEllipse(brush,center-side/2,(Height-side)/2,side,side);
                Rectangle text=new Rectangle(0,0,left-(int)(4*Zoom),detail?Height/2:Height);
                TextRenderer.DrawText(g,Text,Font,text,White,Single);
                if(detail)TextRenderer.DrawText(g,Note,SecondaryFont,new Rectangle(0,Height/2,Width,Height/2),Muted,Single);
                if(Focused&&ShowFocusCues)ControlPaint.DrawFocusRectangle(g,ClientRectangle,Sky,Tile);
            }
        }
        CheckBox Switch(Control parent,string label,string note,int x,int y,int w,int h){
            return Place(parent,new Toggle {Text=label,AccessibleName=label,AccessibleDescription=note,
                SecondaryFont=small,Note=note,Zoom=scale,Font=normal,Checked=true},x,y,w,h);
        }

        class FramedButton : Button {
            public float Zoom;
            public bool Primary, Active, Badge;
            bool hot;
            public FramedButton(){
                Cursor=Cursors.Hand;FlatStyle=FlatStyle.Flat;FlatAppearance.BorderSize=0;
                UseMnemonic=false;
                SetStyle(ControlStyles.UserPaint|ControlStyles.OptimizedDoubleBuffer|ControlStyles.ResizeRedraw,true);
            }
            protected override void OnMouseEnter(EventArgs e){hot=true;Invalidate();base.OnMouseEnter(e);}
            protected override void OnMouseLeave(EventArgs e){hot=false;Invalidate();base.OnMouseLeave(e);}
            protected override void OnPaint(PaintEventArgs e){
                var g=e.Graphics;
                g.Clear(Parent.BackColor);
                var fill=Primary?(hot?Color.FromArgb(63,122,216):Blue):
                    Active?Color.FromArgb(40,65,88):hot?Hover:Secondary;
                var ink=Active?Sky:White;
                if(!Enabled && !Badge){fill=Secondary;ink=Muted;}
                var stroke=Focused&&ShowFocusCues?Sky:Active&&!Badge?Color.FromArgb(75,110,145):fill;
                Box(g,ClientRectangle,6*Zoom,fill,stroke,Math.Max(1,Zoom));
                TextRenderer.DrawText(g,Text,Font,ClientRectangle,ink,Single|TextFormatFlags.HorizontalCenter);
            }
        }
        sealed class Segment : FramedButton {
            public Segment(){AccessibleRole=AccessibleRole.RadioButton;}
        }
        Button ActionButton(Control parent,string caption,int x,int y,int width,bool primary){
            return Place(parent,new FramedButton {Text=caption,Zoom=scale,Primary=primary,
                Font=primary?bold:normal,AccessibleName=caption},x,y,width,36);
        }

        void ChooseMode(int index) {
            if(lockedMode>=0 && lockedMode!=index)return;
            Mode=index;
            if(lockedMode<0){
                for(int i=0;i<2;i++){
                    methods[i].Active=i==index;
                    methods[i].AccessibleDescription=i==index?L("Selected"):"";
                    methods[i].Invalidate();
                }
            }
            ((EditorText)DriveName).Hint=L(index==0?"OptionalName":"RemoteDefaultName");
            dav.Visible=index==0;
            other.Visible=index==1;
        }

        public void FocusInvalid(Control box){
            if(box==null || !box.CanFocus)return;
            box.Focus();
            var input=box as TextBox;
            if(input!=null && !input.UseSystemPasswordChar)input.SelectAll();
        }

        public DriveEditor(IDictionary labels,float dpiScale,Icon icon,int mode,Size available){
            scale=dpiScale;words=labels;lockedMode=mode;
            bool editing=mode>=0;
            normal=new Font("Segoe UI",10);small=new Font("Segoe UI",9);
            bold=new Font("Segoe UI",10,FontStyle.Bold);
            heading=new Font("Segoe UI Semibold",12);
            Font=normal; Icon=icon;
            Text=L(editing?"EditTitle":"NewTitle");
            AutoScaleMode=AutoScaleMode.None;
            BackColor=Canvas;ForeColor=White;
            FormBorderStyle=FormBorderStyle.FixedDialog;
            MaximizeBox=false;MinimizeBox=false;
            StartPosition=FormStartPosition.CenterParent;ShowInTaskbar=false;
            SuspendLayout();

            const int margin=18, gap=16, leftWidth=408, rightWidth=260;
            const int cardHeight=384, footerHeight=74;
            int fullWidth=margin*2+leftWidth+gap+rightWidth;
            Size trim=SizeFromClientSize(Size.Empty);
            int limit=Math.Max(P(240),available.Height-trim.Height-P(16));
            int maxWidth=Math.Max(P(240),available.Width-trim.Width-P(12));
            Stacked=maxWidth<P(fullWidth);
            int plannedWidth=Stacked?leftWidth+margin*2:fullWidth;
            int totalHeight=margin+cardHeight+(Stacked?gap+cardHeight:0);
            int height=Math.Min(limit,P(totalHeight+footerHeight));
            int scrollMargin=(height<P(totalHeight+footerHeight))?SystemInformation.VerticalScrollBarWidth:0;
            ClientSize=new Size(Math.Min(maxWidth,P(plannedWidth)+scrollMargin),height);
            body=new BufferedPanel {BackColor=Canvas,AutoScroll=true,TabIndex=0};
            footer=new BufferedPanel {BackColor=Canvas,TabIndex=1};
            body.SetBounds(0,0,ClientSize.Width,ClientSize.Height-P(footerHeight));
            body.AutoScrollMinSize=new Size(P(plannedWidth),P(totalHeight));
            footer.SetBounds(0,body.Bottom,ClientSize.Width,P(footerHeight));
            Controls.Add(body);Controls.Add(footer);

            connection=Card(leftWidth,false);
            connection.Location=new Point(P(margin),P(margin));
            int right=Stacked?leftWidth:rightWidth;
            drive=Card(right,true);
            drive.Location=Stacked?new Point(P(margin),P(margin+cardHeight+gap)):
                new Point(P(margin+leftWidth+gap),P(margin));
            int usable=right-40;
            if(editing){
                var kind=Place(connection,new FramedButton{Zoom=scale,Text=mode==0?"WebDAV":"rclone",
                    Active=true,Badge=true,Enabled=false,TabStop=false,Font=small,AccessibleRole=AccessibleRole.StaticText},303,17,85,26);
                kind.AccessibleName=L("Connection")+" "+kind.Text;
            }else{
                for(int i=0;i<2;i++){
                    var method=new Segment {Text=i==0?"WebDAV":L("RemoteTab"),Font=small,Zoom=scale};
                    method.AccessibleName=L(i==0?"NewDav":"Existing");
                    int choice=i;
                    method.Click+=delegate { ChooseMode(choice); };
                    methods[i]=Place(connection,method,i==0?187:272,14,i==0?80:116,32);
                }
            }
            dav=Place(connection,new BufferedPanel {BackColor=Tile},20,58,368,215);
            other=Place(connection,new BufferedPanel {BackColor=Tile},20,58,368,215);
            Server=Input(dav,L("HostName"),0,0,258,"nas.example.com",false);
            Port=Input(dav,L("Port"),272,0,96,"443",false);
            tips.SetToolTip(Port,L("PortHint"));
            Folder=Input(dav,L("Path"),0,76,258,"/",false);
            Folder.Text="/";
            Https=Switch(dav,"HTTPS","",272,101,96,36);
            Server.TextChanged+=delegate {
                string address=Server.Text.Trim();
                if(address.StartsWith("https://",StringComparison.OrdinalIgnoreCase)) Https.Checked=true;
                else if(address.StartsWith("http://",StringComparison.OrdinalIgnoreCase)) Https.Checked=false;
            };
            Https.CheckedChanged+=delegate {
                ((EditorText)Port).Hint=Https.Checked?"443":"80";
                string address=Server.Text.Trim();
                string previous=Https.Checked?"http://":"https://";
                if(address.StartsWith(previous,StringComparison.OrdinalIgnoreCase))
                    Server.Text=(Https.Checked?"https://":"http://")+address.Substring(previous.Length);
            };
            UserName=Input(dav,L("User"),0,152,174,"",false);
            Password=Input(dav,L("Password"),188,152,180,editing?L("PasswordKeep"):"",true);
            if(editing)tips.SetToolTip(Password,L("PasswordKeep"));
            Remote=SelectField(other,L("RemoteName"),0,0,258,L("ChooseRemote"));
            RefreshList=ActionButton(other,L("Refresh"),270,25,98,false);
            Subfolder=Input(other,L("Subpath"),0,76,368,"/",false);
            Configure=ActionButton(other,L("Advanced"),0,165,368,false);
            LanUrl=Input(connection,L("OptionalLAN"),20,286,368,"https://nas.local/",false);
            Caption(connection,L("LanHint"),20,351,368,22,small,Muted);
            DriveName=Input(drive,L("DriveName"),20,58,usable,L("OptionalName"),false);
            Letter=SelectField(drive,L("DriveLetter"),20,134,usable,L("NoLetter"));
            Place(drive,new Panel {BackColor=Edge},20,218,usable,1);
            AutoMount=Switch(drive,L("SignInToggle"),L("SignInNote"),20,236,usable,48);
            Network=Switch(drive,L("NetworkToggle"),L("NetworkNote"),20,304,usable,48);
            int edge=(int)Math.Round(footer.Width/scale)-margin;
            SaveCaption=L(editing?"SaveChanges":"AddConnect");
            CancelEdit=ActionButton(footer,L("Cancel"),Math.Max(4,edge-267),18,100,false);
            SaveDrive=ActionButton(footer,SaveCaption,edge-155,18,155,true);
            if(edge<272) {
                CancelEdit.Width=P(80);SaveDrive.Width=P(124);SaveDrive.Left=footer.Width-P(132);
            }
            CancelEdit.DialogResult=DialogResult.Cancel;
            AcceptButton=SaveDrive;CancelButton=CancelEdit;
            ChooseMode(mode==1?1:0);
            ResumeLayout(true);
        }
        protected override void OnShown(EventArgs e) {
            base.OnShown(e);
            if(lockedMode<0)Server.Focus();
            else {
                // Editing starts without selecting (and accidentally replacing) the server.
                Control initial=Mode==0?(Control)Server:Remote;
                initial.Focus();
                if(Mode==0)Server.Select(0,0);
            }
            body.AutoScrollPosition=Point.Empty;
        }
        protected override void Dispose(bool disposing){
            if(disposing){
                tips.Dispose();
                if(normal!=null)normal.Dispose();
                if(small!=null)small.Dispose();
                if(bold!=null)bold.Dispose();
                if(heading!=null)heading.Dispose();
            }
            base.Dispose(disposing);
        }
    }
}


