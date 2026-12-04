using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Imaging;

namespace OnTheWay
{
    // One gesture per view. Keep the live task model updating while the displayed
    // rows are held stable, and save exactly once after a valid drop.
    sealed class TaskSorting
    {
        readonly Desktop desktop;
        readonly ScrollViewer scroll;
        readonly Action refresh;
        FrameworkElement source;
        List<FrameworkElement> group;
        StackPanel panel;
        Rect[] slots;
        int from, target;
        bool valid, settling, deferred;
        Point grab, down;
        Lift lift;
        AdornerLayer layer;
        TimeSpan lastFrame;

        public TaskSorting(Desktop desktop, ScrollViewer scroll, Action refresh, Window window)
        {
            this.desktop = desktop;
            this.scroll = scroll;
            this.refresh = refresh;
            scroll.PreviewMouseMove += Move;
            scroll.PreviewMouseLeftButtonUp += (s,e) =>
            {
                if (source == null || settling) return;
                if (lift != null) Track(e.GetPosition(scroll));
                End(lift != null && valid);
                e.Handled = true;
            };
            scroll.LostMouseCapture += (s,e) => { if (e.OriginalSource == scroll && !settling) End(false); };
            window.PreviewKeyDown += (s,e) =>
            {
                if (source != null && e.Key == Key.Escape) { End(false); e.Handled = true; }
            };
            window.Deactivated += (s,e) => End(false);
            scroll.IsVisibleChanged += (s,e) => { if (!scroll.IsVisible && source != null) End(false); };
        }

        public bool DeferRefresh()
        {
            if (source == null) return false;
            deferred = true;
            return true;
        }

        public void Attach(FrameworkElement view, TaskRow task)
        {
            view.Tag = task;
            var pin = new MenuItem { Header = desktop.T("置顶", "Move to top") };
            pin.Click += (s,e) =>
            {
                var first = desktop.Rows(task.source).FirstOrDefault();
                if (first != null) desktop.Reorder(task.source, task, first.key, false);
            };
            view.ContextMenu = new ContextMenu();
            view.ContextMenu.Items.Add(pin);
            view.PreviewMouseLeftButtonDown += (s,e) =>
            {
                if (source != null) return;
                grab = e.GetPosition(view);
                down = e.GetPosition(scroll);
                if (!scroll.CaptureMouse()) return;
                source = view;
                e.Handled = true;
            };
        }

        void Move(object sender, MouseEventArgs e)
        {
            if (source == null || settling) return;
            if (e.LeftButton != MouseButtonState.Pressed) { End(false); return; }
            var point = e.GetPosition(scroll);
            if (lift == null)
            {
                if ((point - down).Length < 4) return;
                if (!BeginLift()) { End(false); return; }
            }
            Track(point);
            e.Handled = true;
        }

        bool BeginLift()
        {
            layer = AdornerLayer.GetAdornerLayer(scroll);
            if (layer == null) return false;
            panel = (StackPanel)source.Parent;
            string id = ((TaskRow)source.Tag).source;
            group = panel.Children.OfType<FrameworkElement>().Where(v => v.Tag is TaskRow && ((TaskRow)v.Tag).source == id).ToList();
            slots = group.Select(v => LayoutInformation.GetLayoutSlot(v)).ToArray();
            from = target = group.IndexOf(source);
            lift = new Lift(scroll,source);
            layer.Add(lift);
            source.Opacity = .18;
            lastFrame = TimeSpan.Zero;
            CompositionTarget.Rendering += AutoScroll;
            return true;
        }

        void AutoScroll(object sender, EventArgs args)
        {
            var time = ((RenderingEventArgs)args).RenderingTime;
            double dt = lastFrame == TimeSpan.Zero ? 0 : Math.Min(.05,(time-lastFrame).TotalSeconds);
            lastFrame = time;
            var p = Mouse.GetPosition(scroll);
            if (!Inside(p)) return;
            double band = Math.Min(27,scroll.ViewportHeight / 3);
            double speed = p.Y < band ? p.Y - band : Math.Max(0,p.Y - scroll.ViewportHeight + band);
            double offset = Math.Max(0,Math.Min(scroll.ScrollableHeight,scroll.VerticalOffset + speed * 12 * dt));
            if (Math.Abs(offset - scroll.VerticalOffset) > .01)
            {
                scroll.ScrollToVerticalOffset(offset);
                Track(p);
            }
        }

        bool Inside(Point p)
        {
            return p.X >= 0 && p.X < scroll.ViewportWidth && p.Y >= 0 && p.Y < scroll.ViewportHeight;
        }

        void Track(Point point)
        {
            lift.Move(point.X - grab.X,point.Y - grab.Y);
            double y = scroll.TranslatePoint(point,panel).Y;
            // Dashboard sections share one ScrollViewer. The companion's viewport
            // belongs to just one Agent and also accepts drops in its empty tail.
            valid = Inside(point) && (panel.Children.Count == group.Count ||
                (y >= slots[0].Top && y <= slots[slots.Length-1].Bottom));
            int index = from;
            if (valid)
            {
                index = 0;
                for (int i=0; i<slots.Length; i++)
                    if (i != from && y > slots[i].Top + slots[i].Height / 2) index++;
            }
            if (target == index) return;
            target = index;
            for (int i=0; i<group.Count; i++)
            {
                double shift = 0;
                if (i == from) shift = LandingY() - slots[from].Top;
                else if (i > from && i <= target) shift = -slots[from].Height;
                else if (i < from && i >= target) shift = slots[from].Height;
                var transform = group[i].RenderTransform as TranslateTransform;
                if (transform == null || transform.IsFrozen) group[i].RenderTransform = transform = new TranslateTransform();
                Animate(transform,TranslateTransform.YProperty,shift);
            }
        }

        double LandingY()
        {
            return target > from ? slots[target].Bottom - slots[from].Height : slots[target].Top;
        }

        static void Animate(TranslateTransform transform, System.Windows.DependencyProperty property, double to)
        {
            double current = (double)transform.GetValue(property);
            transform.BeginAnimation(property,null);
            transform.SetValue(property,to);
            if (SystemParameters.ClientAreaAnimation && Math.Abs(current-to) > .1)
                transform.BeginAnimation(property,new DoubleAnimation(current,to,TimeSpan.FromMilliseconds(160)) {
                    EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut }, FillBehavior = FillBehavior.Stop });
        }

        void End(bool commit)
        {
            if (source == null || settling) return;
            settling = true;
            CompositionTarget.Rendering -= AutoScroll;
            if (scroll.IsMouseCaptured) scroll.ReleaseMouseCapture();
            if (lift == null || !commit || !SystemParameters.ClientAreaAnimation)
            {
                Finish(commit);
                return;
            }
            var destination = panel.TranslatePoint(new Point(slots[from].Left + source.Margin.Left,
                LandingY() + source.Margin.Top),scroll);
            lift.Land(destination,() => Finish(true));
        }

        void Finish(bool commit)
        {
            var task = (TaskRow)source.Tag;
            var relative = commit && target != from ? (TaskRow)group[target].Tag : null;
            if (lift != null)
            {
                layer.Remove(lift);
                foreach (var row in group) row.ClearValue(UIElement.RenderTransformProperty);
                source.Opacity = 1;
            }
            bool after = target > from, redraw = deferred;
            lift = null; layer = null; source = null; group = null; panel = null; slots = null;
            settling = false; deferred = false;
            if (relative != null && desktop.Reorder(task.source,task,relative.key,after)) return;
            if (redraw) refresh();
        }

        sealed class Lift : Adorner
        {
            readonly ImageSource image;
            readonly Rect frame;
            readonly TranslateTransform position = new TranslateTransform();
            readonly Pen outline = new Pen(Ui.ColorBrush("#778488"),1);
            public Lift(ScrollViewer owner, FrameworkElement row) : base(owner)
            {
                IsHitTestVisible = false;
                var dpi = VisualTreeHelper.GetDpi(row);
                frame = new Rect(0,0,row.ActualWidth,row.ActualHeight);
                var drawing = new DrawingVisual();
                using (var dc = drawing.RenderOpen()) dc.DrawRectangle(new VisualBrush(row),null,frame);
                var snapshot = new RenderTargetBitmap(Math.Max(1,(int)Math.Ceiling(frame.Width*dpi.DpiScaleX)),
                    Math.Max(1,(int)Math.Ceiling(frame.Height*dpi.DpiScaleY)),dpi.PixelsPerInchX,dpi.PixelsPerInchY,PixelFormats.Pbgra32);
                snapshot.Render(drawing);
                snapshot.Freeze();
                image = snapshot;

            }
            protected override void OnRender(DrawingContext dc)
            {
                dc.PushTransform(position);
                var shadow = frame;
                shadow.Offset(0,2);
                dc.DrawRoundedRectangle(Ui.ColorBrush("#18000000"),null,shadow,6,6);
                dc.DrawRoundedRectangle(SystemColors.WindowBrush,outline,frame,6,6);
                dc.DrawImage(image,frame);
                dc.Pop();
            }
            public void Move(double x,double y) { position.X=x; position.Y=y; }
            public void Land(Point p, Action finished)
            {
                Animate(position,TranslateTransform.XProperty,p.X);
                var animation = new DoubleAnimation(position.Y,p.Y,TimeSpan.FromMilliseconds(160)) {
                    EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut } };
                animation.Completed += (s,e) => finished();
                position.BeginAnimation(TranslateTransform.YProperty,animation);
            }
        }
    }
}
