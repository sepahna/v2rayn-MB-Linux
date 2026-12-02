using Avalonia.Controls.Shapes;

namespace v2rayN.Desktop.Views;

public partial class HomeLineView : ReactiveUserControl<StatusBarViewModel>
{
    private static readonly Color DownloadColor = Color.FromRgb(0xFF, 0x43, 0x4B);
    private static readonly Color UploadColor = Color.FromRgb(0xB8, 0xB8, 0xC0);

    public HomeLineView()
    {
        InitializeComponent();
        btnPower.Background = new SolidColorBrush(Color.FromRgb(0xC4, 0x38, 0x38));

        this.WhenActivated(disposables =>
        {
            this.OneWayBind(ViewModel, vm => vm.HomeLineLabel, v => v.txtLabel.Text).DisposeWith(disposables);
            this.OneWayBind(ViewModel, vm => vm.HomeIpText, v => v.txtIp.Text).DisposeWith(disposables);
            this.OneWayBind(ViewModel, vm => vm.HomeFlagText, v => v.txtFlag.FlagText).DisposeWith(disposables);
            this.OneWayBind(ViewModel, vm => vm.HomeHasFlag, v => v.txtFlag.IsVisible).DisposeWith(disposables);
            this.OneWayBind(ViewModel, vm => vm.HomeHasFlag, v => v.txtGlobe.IsVisible, value => !value).DisposeWith(disposables);
            this.OneWayBind(ViewModel, vm => vm.HomeDownloadText, v => v.txtDownload.Text).DisposeWith(disposables);
            this.OneWayBind(ViewModel, vm => vm.HomeUploadText, v => v.txtUpload.Text).DisposeWith(disposables);
            this.OneWayBind(ViewModel, vm => vm.HomeTrafficText, v => v.txtTraffic.Text).DisposeWith(disposables);
            this.OneWayBind(ViewModel, vm => vm.HomeDownloadText, v => v.txtDownload.Foreground, _ => new SolidColorBrush(DownloadColor)).DisposeWith(disposables);
            this.OneWayBind(ViewModel, vm => vm.HomeUploadText, v => v.txtUpload.Foreground, _ => new SolidColorBrush(UploadColor)).DisposeWith(disposables);
            this.BindCommand(ViewModel, vm => vm.ToggleHomeConnectionCmd, v => v.btnPower).DisposeWith(disposables);

            this.WhenAnyValue(v => v.ViewModel.HomeConnected)
                .Subscribe(on => btnPower.Background = new SolidColorBrush(on ? Color.FromRgb(53,168,113) : Color.FromRgb(0xC4, 0x38, 0x38)))
                .DisposeWith(disposables);

            this.WhenAnyValue(v => v.ViewModel.HomeWaveVersion)
                .Subscribe(_ => DrawWave())
                .DisposeWith(disposables);
        });

        txtIp.Tapped += (_, e) =>
        {
            e.Handled = true;
            ViewModel?.ToggleHomeIpCmd.Execute(RxVoid.Default).Subscribe();
        };
        wave.SizeChanged += (_, _) => DrawWave();
    }

    private int _period;
    private DateTime _lastRefresh;
    private void SelectSlide_Click(object? sender, RoutedEventArgs e)
    {
        if (sender is not Button button || !int.TryParse(button.Tag?.ToString(), out int index) || index < 0 || index > 3) return;
        Control[] slides = [liveSlide, speedSlide, monitorSlide, trafficSlide];
        Border[] lines = [line0,line1,line2,line3];
        for (int i=0;i<4;i++) { slides[i].IsVisible = i==index; lines[i].Width=i==index?30:10; lines[i].Background=new SolidColorBrush(i==index?DownloadColor:Color.FromRgb(102,102,108)); }
        _lastRefresh=DateTime.MinValue;
        DrawWave();
    }
    private void Period_Click(object? sender, RoutedEventArgs e)
    {
        if (sender is Button button && int.TryParse(button.Tag?.ToString(),out int period)) { _period=period; _lastRefresh=DateTime.MinValue; RefreshTraffic(); }
    }
    private void RefreshTraffic()
    {
        if (DateTime.UtcNow-_lastRefresh<TimeSpan.FromSeconds(1)) return;
        _lastRefresh=DateTime.UtcNow;
        var stats=DailyTrafficManager.Instance.Snapshot(_period);
        var total=stats.Down+stats.Up;
        trafficTotal.Text=stats.Ready?Utils.HumanFy(total)+" total":"Statistics unavailable";
        trafficBreakdown.Text=$"↓ {Utils.HumanFy(stats.Down)}    ↑ {Utils.HumanFy(stats.Up)}";
        var sweep=total>0?Math.Min(359.9,360d*stats.Down/total):0;
        var radians=(sweep-90)*Math.PI/180;
        trafficArc.Data=sweep>0?Geometry.Parse(FormattableString.Invariant($"M 38,5 A 33,33 0 {(sweep>180?1:0)} 1 {38+33*Math.Cos(radians)},{38+33*Math.Sin(radians)}")):null;
        Button[] periods=[period0,period1,period2];
        for (int i=0;i<3;i++) periods[i].Foreground=i==_period?new SolidColorBrush(DownloadColor):null;
        trafficBars.Children.Clear();
        var max=Math.Max(1L,stats.Bars.Max());
        var width=Math.Clamp((Bounds.Width-130)/stats.Bars.Length-2,3,12);
        foreach (var value in stats.Bars) trafficBars.Children.Add(new Border { Width=width, Height=Math.Max(2,22d*value/max), VerticalAlignment=Avalonia.Layout.VerticalAlignment.Bottom, CornerRadius=new CornerRadius(2), Background=new SolidColorBrush(value>0?DownloadColor:Color.FromRgb(80,80,85)) });
    }
    private System.Net.WebProxy ActiveProxy()=>new($"socks5://{Global.Loopback}:{AppManager.Instance.GetLocalPort(EInboundProtocol.socks)}");
    private async void Monitor_Click(object? sender,RoutedEventArgs e)
    {
        monitorButton.IsEnabled=false; monitorBars.Children.Clear(); monitorResult.Text="Checking…";
        try
        {
            var values=new List<int>();
            for(int i=0;i<4;i++)
            {
                var ms=await ConnectionHandler.GetRealPingTime(ActiveProxy());
                if(ms>0)values.Add(ms);
                monitorBars.Children.Add(new Border { Width=22, Height=ms>0?Math.Clamp(30-ms/40d,7,30):30, VerticalAlignment=Avalonia.Layout.VerticalAlignment.Bottom, CornerRadius=new CornerRadius(3), Background=new SolidColorBrush(ms>0?Color.FromRgb(53,168,113):DownloadColor) });
            }
            monitorResult.Text=values.Count==0?"Proxy unreachable":$"Latency {values.Average():F0} ms | Failed checks {4-values.Count}/4";
        }
        catch { monitorResult.Text="Check failed"; }
        finally { monitorButton.IsEnabled=true; }
    }
    private async void Test_Click(object? sender,RoutedEventArgs e)
    {
        testButton.IsEnabled=false; speedResult.Text="Testing proxy…";
        try
        {
            using var client=new System.Net.Http.HttpClient(new System.Net.Http.SocketsHttpHandler{Proxy=ActiveProxy()}){Timeout=TimeSpan.FromSeconds(20)};
            var sw=System.Diagnostics.Stopwatch.StartNew();
            var bytes=await client.GetByteArrayAsync("https://speed.cloudflare.com/__down?bytes=5000000");
            var down=bytes.Length*8d/1000000/Math.Max(sw.Elapsed.TotalSeconds,.001);
            sw.Restart();
            using var body=new System.Net.Http.ByteArrayContent(new byte[1000000]);
            using var response=await client.PostAsync("https://speed.cloudflare.com/__up",body);
            response.EnsureSuccessStatusCode();
            speedValue.Text=$"↓ {down:F1} Mbps"; speedResult.Text=$"↑ {8d/Math.Max(sw.Elapsed.TotalSeconds,.001):F1} Mbps";
        }
        catch { speedResult.Text="Test failed — check proxy connection"; }
        finally { testButton.IsEnabled=true; }
    }

    private void DrawWave()
    {
        if (!IsVisible || (TopLevel.GetTopLevel(this) is Window window && window.WindowState == WindowState.Minimized)) return;
        if (trafficSlide.IsVisible) RefreshTraffic();
        if (!liveSlide.IsVisible) return;
        wave.Children.Clear();
        if (ViewModel == null || wave.Bounds.Width < 2)
        {
            return;
        }

        var width = wave.Bounds.Width;
        var height = wave.Bounds.Height;
        wave.Children.Add(new Line
        {
            StartPoint = new Point(0, height - 1),
            EndPoint = new Point(width, height - 1),
            Stroke = new SolidColorBrush(Color.FromArgb(0x40, 0x88, 0x88, 0x88)),
            StrokeThickness = 1
        });
        AddSeries(ViewModel.HomeDownloadWave, width, height, DownloadColor);
        AddSeries(ViewModel.HomeUploadWave, width, height, UploadColor);
    }

    private void AddSeries(double[] values, double width, double height, Color color)
    {
        if (values.Length < 2)
        {
            return;
        }

        var max = 1d;
        foreach (var value in values)
        {
            if (value > max)
            {
                max = value;
            }
        }

        var step = width / (values.Length - 1);
        var points = new Point[values.Length];
        for (var i = 0; i < values.Length; i++)
        {
            var y = height - 1 - (values[i] / max) * (height - 2);
            points[i] = new Point(i * step, y);
        }

        var line = new PathFigure { StartPoint = points[0], IsClosed = false };
        var fill = new PathFigure { StartPoint = new Point(0, height - 1), IsClosed = true };
        fill.Segments.Add(new LineSegment { Point = points[0] });
        for (var i = 0; i < points.Length - 1; i++)
        {
            var midX = (points[i].X + points[i + 1].X) / 2;
            line.Segments.Add(Curve(points[i], points[i + 1], midX));
            fill.Segments.Add(Curve(points[i], points[i + 1], midX));
        }

        fill.Segments.Add(new LineSegment { Point = new Point(width, height - 1) });

        wave.Children.Add(new Avalonia.Controls.Shapes.Path
        {
            Fill = new SolidColorBrush(Color.FromArgb(0x29, color.R, color.G, color.B)),
            Data = GeometryOf(fill)
        });
        wave.Children.Add(new Avalonia.Controls.Shapes.Path
        {
            Stroke = new SolidColorBrush(color),
            StrokeThickness = 1.6,
            Data = GeometryOf(line)
        });
    }

    private static BezierSegment Curve(Point start, Point end, double midX)
    {
        return new BezierSegment
        {
            Point1 = new Point(midX, start.Y),
            Point2 = new Point(midX, end.Y),
            Point3 = end
        };
    }

    private static PathGeometry GeometryOf(PathFigure figure)
    {
        var figures = new PathFigures { figure };
        return new PathGeometry { Figures = figures };
    }
}
