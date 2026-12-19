using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace Flow {
    // All fonts are process-private. The static outlines are derived from the
    // approved Inter Variable 4.1 asset, with separate family names for GDI+.
    public static class ThemeFonts {
        const uint FR_PRIVATE = 0x10;
        [DllImport("gdi32.dll", CharSet=CharSet.Unicode)] static extern int AddFontResourceEx(string file, uint flags, IntPtr reserved);
        [DllImport("gdi32.dll", CharSet=CharSet.Unicode)] static extern bool RemoveFontResourceEx(string file, uint flags, IntPtr reserved);
        static PrivateFontCollection collection;
        static readonly List<string> registered = new List<string>();
        static readonly Dictionary<string,Font> cache = new Dictionary<string,Font>();
        static FontFamily ui, display;
        public static bool Loaded { get { return ui != null && display != null; } }
        public static void Initialize(string directory) {
            if (Loaded) return;
            try {
                collection = new PrivateFontCollection();
                foreach (string name in new[]{"BlackIceUI.ttf","BlackIceDisplay.ttf"}) {
                    string path = Path.Combine(directory,name);
                    if (!File.Exists(path) || AddFontResourceEx(path,FR_PRIVATE,IntPtr.Zero) < 1)
                        throw new IOException("FLOW private font unavailable: "+name);
                    registered.Add(path);
                    collection.AddFontFile(path);
                }
                foreach (FontFamily family in collection.Families) {
                    if (family.Name == "Black Ice UI") ui = family;
                    else if (family.Name == "Black Ice Display") display = family;
                    else family.Dispose();
                }
                if (!Loaded || !ui.IsStyleAvailable(FontStyle.Regular) || !display.IsStyleAvailable(FontStyle.Regular))
                    throw new InvalidOperationException("FLOW private font family unavailable.");
            } catch { Release(); throw; }
        }
        public static Font Get(bool heading, float size) {
            string key = (heading ? "H" : "U")+size.ToString(System.Globalization.CultureInfo.InvariantCulture);
            Font f;
            if (!cache.TryGetValue(key,out f)) {
                if (!Loaded) throw new InvalidOperationException("FLOW fonts not initialized.");
                f = new Font(heading ? display : ui,size,FontStyle.Regular,GraphicsUnit.Point);
                cache.Add(key,f);
            }
            return f;
        }
        public static void Release() {
            foreach (Font f in cache.Values) f.Dispose();
            cache.Clear();
            if (ui != null) ui.Dispose();
            if (display != null) display.Dispose();
            ui = display = null;
            if (collection != null) { collection.Dispose(); collection = null; }
            foreach (string p in registered) RemoveFontResourceEx(p,FR_PRIVATE,IntPtr.Zero);
            registered.Clear();
        }
    }

    public static class ThemeControls {
        internal static Color Bg, Panel, Header, Raised, Hover, Pressed, Border, Fg, Muted, Disabled, Accent, Primary, PrimaryHover, OnPrimary;
        internal static bool Dark;
        public static int ActiveAnimations { get; internal set; }
        [DllImport("user32.dll")] static extern bool SystemParametersInfo(uint action, uint param, out int value, uint flags);
        [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr hwnd,int attribute,ref int value,int size);
        public static bool MotionEnabled {
            get {
                if(SystemInformation.HighContrast) return false;
                int enabled;
                return SystemParametersInfo(0x1042,0,out enabled,0) && enabled != 0;
            }
        }
        public static void Configure(bool dark,Color bg,Color panel,Color header,Color raised,Color hover,Color pressed,
            Color border,Color fg,Color muted,Color disabled,Color accent,Color primary,Color primaryHover,Color onPrimary) {
            Dark=dark; Bg=bg; Panel=panel; Header=header; Raised=raised; Hover=hover; Pressed=pressed; Border=border;
            Fg=fg; Muted=muted; Disabled=disabled; Accent=accent; Primary=primary; PrimaryHover=primaryHover; OnPrimary=onPrimary;
        }
        internal static readonly TextFormatFlags TextFlags = TextFormatFlags.VerticalCenter |
            TextFormatFlags.EndEllipsis | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix;
        internal static GraphicsPath Round(RectangleF r,float radius) {
            GraphicsPath path = new GraphicsPath();
            float d=Math.Min(Math.Min(r.Width,r.Height),radius*2);
            if(d<=1) { path.AddRectangle(r); return path; }
            path.AddArc(r.Left,r.Top,d,d,180,90); path.AddArc(r.Right-d,r.Top,d,d,270,90);
            path.AddArc(r.Right-d,r.Bottom-d,d,d,0,90); path.AddArc(r.Left,r.Bottom-d,d,d,90,90);
            path.CloseFigure(); return path;
        }
        internal static Color Blend(Color a,Color b,double t) {
            t=Math.Max(0,Math.Min(1,t));
            return Color.FromArgb((int)(a.R+(b.R-a.R)*t),(int)(a.G+(b.G-a.G)*t),(int)(a.B+(b.B-a.B)*t));
        }
        static int ColorRef(Color c) { return c.R | (c.G<<8) | (c.B<<16); }
        static void SetCaption(Form f) {
            if(!f.IsHandleCreated || SystemInformation.HighContrast) return;
            try {
                int dark=Dark?1:0; DwmSetWindowAttribute(f.Handle,20,ref dark,4);
                int c=ColorRef(Header), text=ColorRef(Fg), border=ColorRef(Border);
                DwmSetWindowAttribute(f.Handle,35,ref c,4);
                DwmSetWindowAttribute(f.Handle,36,ref text,4);
                DwmSetWindowAttribute(f.Handle,34,ref border,4);
            } catch (DllNotFoundException) {} catch (EntryPointNotFoundException) {}
        }
        public static void StyleWindow(Form f) {
            f.HandleCreated += delegate { SetCaption(f); };
            SetCaption(f);
        }
        public static void StyleTextBox(TextBoxBase box) {
            box.BorderStyle=BorderStyle.FixedSingle;
            // Keep the native editing surface and scrollbar for keyboard/IME/accessibility.
            if(Dark) box.BorderStyle=BorderStyle.None;
        }
        public static void StyleList(ListBox list) {
            if(list is CheckedListBox || list.DrawMode!=DrawMode.Normal) return;
            list.DrawMode=DrawMode.OwnerDrawFixed;
            list.ItemHeight=Math.Max(list.ItemHeight,list.Font.Height+5);
            list.DrawItem+=delegate(object sender,DrawItemEventArgs e) {
                bool selected=(e.State&DrawItemState.Selected)!=0;
                Color b=selected?Primary:Panel;
                using(var brush=new SolidBrush(b)) e.Graphics.FillRectangle(brush,e.Bounds);
                if(e.Index>=0 && e.Index<list.Items.Count)
                    TextRenderer.DrawText(e.Graphics,list.GetItemText(list.Items[e.Index]),list.Font,
                        Rectangle.Inflate(e.Bounds,-4,0),selected?OnPrimary:(list.Enabled?Fg:Disabled),TextFlags|TextFormatFlags.Left);
                if((e.State&DrawItemState.Focus)!=0) ControlPaint.DrawFocusRectangle(e.Graphics,e.Bounds,selected?OnPrimary:Fg,b);
            };
        }
        public static void StyleDetails(ListView view) {
            if(view.View!=View.Details || view.OwnerDraw) return;
            view.OwnerDraw=true;
            view.DrawColumnHeader+=delegate(object sender,DrawListViewColumnHeaderEventArgs e) {
                using(var brush=new SolidBrush(Header)) e.Graphics.FillRectangle(brush,e.Bounds);
                TextRenderer.DrawText(e.Graphics,e.Header.Text,view.Font,Rectangle.Inflate(e.Bounds,-6,0),Fg,TextFlags|TextFormatFlags.Left);
                using(var pen=new Pen(Border)) e.Graphics.DrawLine(pen,e.Bounds.Right-1,e.Bounds.Top,e.Bounds.Right-1,e.Bounds.Bottom);
            };
            view.DrawItem+=delegate(object sender,DrawListViewItemEventArgs e) { if(view.View!=View.Details) e.DrawDefault=true; };
            view.DrawSubItem+=delegate(object sender,DrawListViewSubItemEventArgs e) {
                bool selected=e.Item.Selected;
                Color b=selected?Primary:Panel;
                using(var brush=new SolidBrush(b)) e.Graphics.FillRectangle(brush,e.Bounds);
                var rect=Rectangle.Inflate(e.Bounds,-5,0);
                TextRenderer.DrawText(e.Graphics,e.SubItem.Text,view.Font,rect,selected?OnPrimary:Fg,TextFlags|TextFormatFlags.Left);
                if(e.Item.Focused && view.Focused && e.ColumnIndex==0) ControlPaint.DrawFocusRectangle(e.Graphics,e.Bounds,selected?OnPrimary:Fg,b);
            };
        }
        public static void StyleMenu(ContextMenuStrip menu) {
            menu.Font=ThemeFonts.Get(false,10);
            menu.BackColor=Panel; menu.ForeColor=Fg;
            menu.Renderer=new ToolStripProfessionalRenderer(new FlowMenuColors());
            foreach(ToolStripItem item in menu.Items) {item.ForeColor=Fg;item.BackColor=Panel;}
        }
        sealed class FlowMenuColors : ProfessionalColorTable {
            public override Color ToolStripDropDownBackground {get{return Panel;}}
            public override Color ImageMarginGradientBegin {get{return Panel;}}
            public override Color ImageMarginGradientMiddle {get{return Panel;}}
            public override Color ImageMarginGradientEnd {get{return Panel;}}
            public override Color MenuItemSelected {get{return Hover;}}
            public override Color MenuItemSelectedGradientBegin {get{return Hover;}}
            public override Color MenuItemSelectedGradientEnd {get{return Hover;}}
            public override Color MenuItemBorder {get{return Border;}}
            public override Color MenuBorder {get{return Border;}}
        }
    }

    // One finite timer per *active* transition. No timer is created at rest,
    // and both normal completion and control disposal release it.
    public sealed class FlowButton : Button {
        bool over, down;
        Color from, to, current;
        bool colorReady;
        Timer animation;
        Stopwatch clock;
        public FlowButton() {
            SetStyle(ControlStyles.UserPaint|ControlStyles.AllPaintingInWmPaint|ControlStyles.OptimizedDoubleBuffer,true);
            FlatStyle=FlatStyle.Flat; FlatAppearance.BorderSize=0; UseVisualStyleBackColor=false;
        }
        Color Target() {
            if(!Enabled) return ThemeControls.Raised;
            if(down) return BackColor==ThemeControls.Primary?ThemeControls.PrimaryHover:ThemeControls.Pressed;
            if(over) return BackColor==ThemeControls.Primary?ThemeControls.PrimaryHover:ThemeControls.Hover;
            return BackColor;
        }
        void EndAnimation() {
            if(animation==null) return;
            animation.Stop(); animation.Dispose(); animation=null; clock=null; ThemeControls.ActiveAnimations--;
        }
        void Change(bool animate) {
            Color dest=Target();
            if(colorReady && dest==to && (animation!=null || current==dest)) return;
            EndAnimation(); to=dest;
            if(!colorReady || !animate || !Visible || !IsHandleCreated || !ThemeControls.MotionEnabled || current==dest) {
                colorReady=true; current=dest; Invalidate(); return;
            }
            from=current; clock=Stopwatch.StartNew();
            animation=new Timer(); animation.Interval=15; ThemeControls.ActiveAnimations++;
            animation.Tick+=delegate {
                double t=clock.Elapsed.TotalMilliseconds/150.0;
                current=ThemeControls.Blend(from,to,t);
                if(t>=1) {current=to; EndAnimation();}
                Invalidate();
            };
            animation.Start();
        }
        protected override void OnBackColorChanged(EventArgs e) {base.OnBackColorChanged(e);Change(false);}
        protected override void OnEnabledChanged(EventArgs e) {base.OnEnabledChanged(e);down=false;Change(false);}
        protected override void OnMouseEnter(EventArgs e) {base.OnMouseEnter(e);over=true;Change(true);}
        protected override void OnMouseLeave(EventArgs e) {base.OnMouseLeave(e);over=down=false;Change(true);}
        protected override void OnMouseDown(MouseEventArgs e) {base.OnMouseDown(e);if(e.Button==MouseButtons.Left){down=true;Change(true);}}
        protected override void OnMouseUp(MouseEventArgs e) {base.OnMouseUp(e);down=false;Change(true);}
        protected override void OnKeyDown(KeyEventArgs e) {base.OnKeyDown(e);if(e.KeyCode==Keys.Space){down=true;Change(true);}}
        protected override void OnKeyUp(KeyEventArgs e) {base.OnKeyUp(e);down=false;Change(true);}
        protected override void OnLostFocus(EventArgs e) {base.OnLostFocus(e);down=false;Change(false);Invalidate();}
        protected override void OnGotFocus(EventArgs e) {base.OnGotFocus(e);Invalidate();}
        protected override void OnVisibleChanged(EventArgs e) {base.OnVisibleChanged(e);if(!Visible){over=down=false;EndAnimation();current=to=Target();}Invalidate();}
        protected override void OnPaint(PaintEventArgs e) {
            if(SystemInformation.HighContrast){base.OnPaint(e);return;}
            if(!colorReady){current=to=Target();colorReady=true;}
            Graphics g=e.Graphics; g.Clear(Parent==null?ThemeControls.Bg:Parent.BackColor);
            if(Width<3||Height<3)return;
            g.SmoothingMode=SmoothingMode.AntiAlias;
            float radius=8*g.DpiX/96f;
            using(var path=ThemeControls.Round(new RectangleF(.5f,.5f,Width-1f,Height-1f),radius))
            using(var brush=new SolidBrush(current))
            using(var pen=new Pen(Focused?ThemeControls.Accent:(BackColor==ThemeControls.Primary?ThemeControls.Primary:ThemeControls.Border))) {
                g.FillPath(brush,path);g.DrawPath(pen,path);
            }
            TextFormatFlags flags=ThemeControls.TextFlags;
            if(TextAlign==ContentAlignment.MiddleLeft || TextAlign==ContentAlignment.TopLeft || TextAlign==ContentAlignment.BottomLeft)
                flags|=TextFormatFlags.Left;
            else if(TextAlign==ContentAlignment.MiddleRight || TextAlign==ContentAlignment.TopRight || TextAlign==ContentAlignment.BottomRight)
                flags|=TextFormatFlags.Right;
            else flags|=TextFormatFlags.HorizontalCenter;
            var bounds=new Rectangle(4+Padding.Left,Padding.Top,Math.Max(0,Width-Padding.Horizontal-8),Math.Max(0,Height-Padding.Vertical));
            TextRenderer.DrawText(g,Text,Font,bounds,Enabled?ForeColor:ThemeControls.Disabled,flags);
            if(Focused && ShowFocusCues) ControlPaint.DrawFocusRectangle(g,Rectangle.Inflate(ClientRectangle,-5,-5),ThemeControls.Fg,current);
        }
        protected override void Dispose(bool disposing) {if(disposing) EndAnimation();base.Dispose(disposing);}
    }

    // Native ComboBox retains all mouse, keyboard, search and accessibility
    // semantics; the exposed list and visible arrow/border get the same palette.
    public sealed class FlowComboBox : ComboBox {
        bool styled;
        public void ApplyTheme() {
            if(styled) return;
            styled=true; FlatStyle=FlatStyle.Flat;
            BackColor=ThemeControls.Panel; ForeColor=ThemeControls.Fg;
            if(DropDownStyle==ComboBoxStyle.DropDownList) {
                DrawMode=DrawMode.OwnerDrawFixed;
                ItemHeight=Math.Max(ItemHeight,Font.Height+4);
            }
        }
        protected override void OnDrawItem(DrawItemEventArgs e) {
            if(!styled || SystemInformation.HighContrast){base.OnDrawItem(e);return;}
            bool edit=(e.State&DrawItemState.ComboBoxEdit)!=0;
            bool selected=!edit&&(e.State&DrawItemState.Selected)!=0;
            Color b=selected?ThemeControls.Primary:ThemeControls.Panel;
            using(var brush=new SolidBrush(b)) e.Graphics.FillRectangle(brush,e.Bounds);
            if(e.Index>=0&&e.Index<Items.Count)
                TextRenderer.DrawText(e.Graphics,GetItemText(Items[e.Index]),Font,Rectangle.Inflate(e.Bounds,-4,0),
                    Enabled?(selected?ThemeControls.OnPrimary:ThemeControls.Fg):ThemeControls.Disabled,ThemeControls.TextFlags|TextFormatFlags.Left);
            if((e.State&DrawItemState.Focus)!=0 && !edit) ControlPaint.DrawFocusRectangle(e.Graphics,e.Bounds,ThemeControls.Fg,b);
        }
        void PaintFrame(Graphics g) {
            if(!styled || SystemInformation.HighContrast || DropDownStyle!=ComboBoxStyle.DropDownList || Width<10||Height<5) return;
            int w=Math.Min(Width/2,Math.Max(SystemInformation.VerticalScrollBarWidth,20));
            var arrow=new Rectangle(Width-w-2,1,w+1,Height-2);
            using(var brush=new SolidBrush(ThemeControls.Panel)) g.FillRectangle(brush,arrow);
            using(var pen=new Pen(Focused?ThemeControls.Accent:ThemeControls.Border)) {
                g.DrawRectangle(pen,0,0,Width-1,Height-1);
                g.DrawRectangle(pen,1,1,Width-3,Height-3);
                int x=arrow.Left+arrow.Width/2, y=arrow.Top+arrow.Height/2;
                pen.Color=Enabled?ThemeControls.Fg:ThemeControls.Disabled;
                pen.Width=1.5f;g.DrawLines(pen,new[]{new Point(x-4,y-2),new Point(x,y+2),new Point(x+4,y-2)});
            }
        }
        protected override void WndProc(ref Message m) {
            base.WndProc(ref m);
            if(styled && !IsDisposed && IsHandleCreated && m.Msg==0x000F) {
                using(Graphics g=Graphics.FromHwnd(Handle)) PaintFrame(g);
            } else if(styled && (m.Msg==0x0318 || m.Msg==0x0317) && m.WParam!=IntPtr.Zero) {
                using(Graphics g=Graphics.FromHdc(m.WParam)) PaintFrame(g);
            }
        }
        protected override void OnGotFocus(EventArgs e){base.OnGotFocus(e);Invalidate();}
        protected override void OnLostFocus(EventArgs e){base.OnLostFocus(e);Invalidate();}
        protected override void OnDropDownClosed(EventArgs e){base.OnDropDownClosed(e);Invalidate();}
    }

    // Preserve native TabControl selection and accessibility. Paint only
    // header/chrome, not the contents of the tab page.
    public sealed class FlowTabs : TabControl {
        bool styled, updatingSize;
        public void ApplyTheme() {
            if(styled)return;
            DrawMode=TabDrawMode.OwnerDrawFixed; SizeMode=TabSizeMode.Fixed;
            foreach(TabPage page in TabPages) page.UseVisualStyleBackColor=false;
            styled=true;
            SizeTabs();
        }
        void SizeTabs() {
            if(!styled || updatingSize || TabPages.Count==0)return;
            updatingSize=true;
            try {
                int width=76;
                foreach(TabPage page in TabPages) width=Math.Max(width,TextRenderer.MeasureText(page.Text,Font).Width+26);
                int fit=Math.Max(1,(ClientSize.Width-10)/TabPages.Count);
                Size size=new Size(Math.Min(width,fit),Math.Max(30,Font.Height+14));
                if(ItemSize!=size)ItemSize=size;
                Invalidate();
            } finally {updatingSize=false;}
        }
        protected override void OnFontChanged(EventArgs e){base.OnFontChanged(e);SizeTabs();}
        protected override void OnSizeChanged(EventArgs e){base.OnSizeChanged(e);SizeTabs();}
        protected override void OnControlAdded(ControlEventArgs e){base.OnControlAdded(e);SizeTabs();}
        protected override void OnControlRemoved(ControlEventArgs e){base.OnControlRemoved(e);SizeTabs();}
        protected override void OnSelectedIndexChanged(EventArgs e){base.OnSelectedIndexChanged(e);Invalidate();}
        void PaintTab(Graphics g,int index,Rectangle r) {
            if(index<0||index>=TabPages.Count||r.Width<2||r.Height<2)return;
            bool active=index==SelectedIndex;
            r.Inflate(-1,-1);
            using(var brush=new SolidBrush(active?ThemeControls.Raised:ThemeControls.Panel))g.FillRectangle(brush,r);
            if(active)using(var pen=new Pen(ThemeControls.Accent,2))g.DrawLine(pen,r.Left+2,r.Bottom-2,r.Right-2,r.Bottom-2);
            TextRenderer.DrawText(g,TabPages[index].Text,Font,Rectangle.Inflate(r,-5,0),active?ThemeControls.Fg:ThemeControls.Muted,
                ThemeControls.TextFlags|TextFormatFlags.HorizontalCenter);
            if(active&&Focused&&ShowFocusCues)ControlPaint.DrawFocusRectangle(g,Rectangle.Inflate(r,-3,-3),ThemeControls.Fg,ThemeControls.Raised);
        }
        protected override void OnDrawItem(DrawItemEventArgs e) {
            if(!styled||SystemInformation.HighContrast){base.OnDrawItem(e);return;}PaintTab(e.Graphics,e.Index,e.Bounds);
        }
        void PaintChrome(Graphics g) {
            if(!styled||SystemInformation.HighContrast||Alignment!=TabAlignment.Top||TabPages.Count==0)return;
            Rectangle area=DisplayRectangle, box=ClientRectangle;
            using(var brush=new SolidBrush(ThemeControls.Panel))g.FillRectangle(brush,0,0,box.Width,Math.Max(0,area.Top));
            using(var brush=new SolidBrush(ThemeControls.Bg)) {
                g.FillRectangle(brush,0,area.Top,Math.Max(0,area.Left),Math.Max(0,box.Height-area.Top));
                g.FillRectangle(brush,area.Right,area.Top,Math.Max(0,box.Right-area.Right),Math.Max(0,box.Height-area.Top));
                g.FillRectangle(brush,area.Left,area.Bottom,Math.Max(0,area.Width),Math.Max(0,box.Bottom-area.Bottom));
            }
            for(int i=0;i<TabPages.Count;i++)PaintTab(g,i,GetTabRect(i));
        }
        protected override void WndProc(ref Message m) {
            base.WndProc(ref m);
            if(styled&&!IsDisposed&&IsHandleCreated&&m.Msg==0x000F) {
                using(Graphics g=Graphics.FromHwnd(Handle))PaintChrome(g);
            }else if(styled&&m.Msg==0x0318&&m.WParam!=IntPtr.Zero) {
                using(Graphics g=Graphics.FromHdc(m.WParam))PaintChrome(g);
            }
        }
    }

    // The title is real text, including the red period, and remains available
    // to accessibility tools throughout the short one-shot animation.
    public sealed class FlowBrand : Label {
        Timer timer;
        Stopwatch clock;
        int elapsed=1500;
        public bool Animating {get{return timer!=null;}}
        public FlowBrand() {
            Text="FLOW."; AccessibleName="FLOW.";AutoSize=false;
            SetStyle(ControlStyles.UserPaint|ControlStyles.OptimizedDoubleBuffer,true);
        }
        public void StartAnimation() {
            if(!ThemeControls.MotionEnabled||timer!=null||IsDisposed)return;
            elapsed=0;clock=Stopwatch.StartNew();timer=new Timer();timer.Interval=30;ThemeControls.ActiveAnimations++;
            timer.Tick+=delegate {
                elapsed=(int)clock.ElapsedMilliseconds;
                if(elapsed>=1420)EndAnimation();
                Invalidate();
            };
            timer.Start();Invalidate();
        }
        void EndAnimation() {
            if(timer!=null){timer.Stop();timer.Dispose();timer=null;clock=null;ThemeControls.ActiveAnimations--;}
            elapsed=1500;
        }
        protected override void OnPaint(PaintEventArgs e) {
            if(SystemInformation.HighContrast){base.OnPaint(e);return;}
            var g=e.Graphics;g.Clear(Parent==null?ThemeControls.Header:Parent.BackColor);
            g.TextRenderingHint=TextRenderingHint.AntiAliasGridFit;
            int count=elapsed>=490?5:Math.Max(0,(elapsed-90)/100+1);
            if(elapsed<90)count=0;
            float x=2,y=Math.Max(0,(Height-Font.GetHeight(g))/2f);
            float overlap=2.2f*g.DpiX/96f;
            using(var format=(StringFormat)StringFormat.GenericTypographic.Clone())
            using(var fg=new SolidBrush(ForeColor))
            using(var red=new SolidBrush(ThemeControls.Accent)) {
                for(int i=0;i<count;i++){
                    string c=Text.Substring(i,1);
                    g.DrawString(c,Font,i==4?red:fg,x,y,format);
                    x+=g.MeasureString(c,Font,PointF.Empty,format).Width-overlap;
                }
                bool caret=elapsed<500||(elapsed<680)||(elapsed>=850&&elapsed<1020)||(elapsed>=1190&&elapsed<1360);
                if(caret)g.FillRectangle(red,x+1,y+Font.GetHeight(g)*.18f,Math.Max(1,2*g.DpiX/96f),Font.GetHeight(g)*.67f);
            }
        }
        protected override void OnVisibleChanged(EventArgs e){base.OnVisibleChanged(e);if(!Visible)EndAnimation();}
        protected override void Dispose(bool disposing){if(disposing)EndAnimation();base.Dispose(disposing);}
    }
}
