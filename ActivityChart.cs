using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

namespace RcloneDrives {
    // One history per mounted process. Only speed samples are retained, in memory.
    public sealed class SpeedHistory {
        internal struct Sample {
            public DateTime At;
            public double Up, Down;
        }
        internal readonly List<Sample> Points = new List<Sample>();
        public int Count { get { return Points.Count; } }
        public double Peak { get; private set; }
        public void Record(DateTime time, double up, double down) {
            if (Count > 0) {
                int order = time.CompareTo(Points[Count - 1].At);
                if (order == 0) return;
                if (order < 0) Points.Clear();
            }
            while (Count > 0 && (Count >= 90 || (time - Points[0].At).TotalSeconds > 60))
                Points.RemoveAt(0);
            Points.Add(new Sample { At = time, Up = Clean(up), Down = Clean(down) });
            Peak = 0;
            foreach (Sample p in Points) Peak = Math.Max(Peak, Math.Max(p.Up, p.Down));
        }
        static double Clean(double speed) {
            return (Double.IsNaN(speed) || Double.IsInfinity(speed) || speed < 0) ? 0 : speed;
        }
    }

    public sealed class ActivityChart : Control {
        public SpeedHistory History { get; set; }
        public ActivityChart() {
            DoubleBuffered = true;
            ResizeRedraw = true;
            TabStop = false;
            AccessibleRole = AccessibleRole.Graphic;
        }
        protected override void OnPaint(PaintEventArgs e) {
            base.OnPaint(e);
            if (Width < 5 || Height < 5) return;
            Graphics g = e.Graphics;
            using (var grid = new Pen(Color.FromArgb(65, 131, 152, 176))) {
                for (int i = 0; i <= 4; i++) {
                    int x = i * (Width - 1) / 4;
                    g.DrawLine(grid, x, 0, x, Height - 1);
                }
                g.DrawLine(grid, 0, Height - 1, Width, Height - 1);
            }
            if (History == null || History.Count < 2 || History.Peak <= 0) return;
            var state = g.Save();
            try {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                DrawSeries(g, Color.FromArgb(169,205,251), true);
                DrawSeries(g, Color.FromArgb(118,228,180), false);
            } finally { g.Restore(state); }
        }
        void DrawSeries(Graphics g, Color color, bool upload) {
            var samples = History.Points;
            DateTime end = samples[samples.Count-1].At;
            float scale = g.DpiX / 96f;
            float bottom = Height - scale;
            using (var pen = new Pen(color, Math.Max(1, 1.45f * scale)))
            using (var fill = new SolidBrush(Color.FromArgb(29, color))) {
                PointF prev = PointF.Empty;
                DateTime last = DateTime.MinValue;
                foreach (SpeedHistory.Sample p in samples) {
                    double value = upload ? p.Up : p.Down;
                    var point = new PointF((Width-1) * (float)(1-(end-p.At).TotalSeconds/60),
                        bottom - (float)(value / History.Peak) * (bottom - 2*scale));
                    // Never interpolate through missing observations or sleep.
                    if ((p.At - last).TotalSeconds < 9 && (prev.Y < bottom || point.Y < bottom)) {
                        g.FillPolygon(fill, new [] {prev, point, new PointF(point.X, bottom), new PointF(prev.X, bottom)});
                        g.DrawLine(pen, prev, point);
                    }
                    prev = point;
                    last = p.At;
                }
            }
        }
    }

    public static class SpaceMeter {
        public static void Attach(DataGridView table, float scale) {
            table.CellPainting += delegate(object sender, DataGridViewCellPaintingEventArgs e) {
                if (e.RowIndex < 0 || e.ColumnIndex != 4 || SystemInformation.HighContrast) return;
                object tag = table.Rows[e.RowIndex].Cells[e.ColumnIndex].Tag;
                if (!(tag is double)) return;
                double ratio = (double)tag;
                if (ratio < 0 || ratio > 1 || Double.IsNaN(ratio)) return;
                Rectangle b = e.CellBounds;
                int x = b.X + (int)(15 * scale), y = b.Bottom - (int)(11 * scale);
                int w = Math.Min((int)(90 * scale), b.Width - (int)(28 * scale));
                int h = Math.Max(2, (int)(3 * scale));
                if (w <= 0) return;
                e.Paint(e.ClipBounds, DataGridViewPaintParts.All);
                using (var track = new SolidBrush(Color.FromArgb(65, 76, 87)))
                using (var bar = new SolidBrush(ratio < 0.10 ? Color.FromArgb(255,179,120) : Color.FromArgb(119,173,227))) {
                    e.Graphics.FillRectangle(track,x,y,w,h);
                    e.Graphics.FillRectangle(bar,x,y,(int)Math.Round(w*ratio),h);
                }
                e.Handled = true;
            };
        }
    }
}
