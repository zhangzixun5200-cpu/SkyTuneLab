//
//  SAPFloatingPanel.m
//  SkyAutoPlay
//

#import "SAPFloatingPanel.h"

@interface SAPFloatingPanel ()
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIProgressView *progressView;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *playPauseBtn;
@property (nonatomic, strong) UIButton *stopBtn;
@property (nonatomic, strong) UIButton *importBtn;
@property (nonatomic, strong) UIButton *calibrateBtn;
@property (nonatomic, strong) UIButton *selfTestBtn;
@property (nonatomic, strong) UISlider *speedSlider;
@property (nonatomic, strong) UILabel *speedLabel;
@property (nonatomic, strong) UILabel *toastLabel;
@property (nonatomic, assign) BOOL playing;
@end

@implementation SAPFloatingPanel

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.72];
        self.layer.cornerRadius = 12;
        self.clipsToBounds = YES;
        [self _buildUI];
        [self _addDragGesture];
    }
    return self;
}

- (void)_buildUI {
    CGFloat w = self.bounds.size.width;
    CGFloat pad = 12;

    _titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(pad, 10, w - 2*pad, 22)];
    _titleLabel.text = @"SkyAutoPlay · 未载入曲谱";
    _titleLabel.textColor = [UIColor whiteColor];
    _titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [self addSubview:_titleLabel];

    _progressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    _progressView.frame = CGRectMake(pad, 38, w - 2*pad, 4);
    _progressView.progress = 0;
    [self addSubview:_progressView];

    _statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(pad, 48, w - 2*pad, 18)];
    _statusLabel.text = @"状态：待机";
    _statusLabel.textColor = [UIColor lightGrayColor];
    _statusLabel.font = [UIFont systemFontOfSize:11];
    [self addSubview:_statusLabel];

    CGFloat btnY = 74, btnH = 34, gap = 6;
    CGFloat bw = (w - 2*pad - gap*4) / 5.0;
    _playPauseBtn = [self _button:@"▶" frame:CGRectMake(pad, btnY, bw, btnH)];
    [_playPauseBtn addTarget:self action:@selector(_playPauseTapped) forControlEvents:UIControlEventTouchUpInside];
    _stopBtn = [self _button:@"⏹" frame:CGRectMake(pad + (bw+gap), btnY, bw, btnH)];
    [_stopBtn addTarget:self action:@selector(_stopTapped) forControlEvents:UIControlEventTouchUpInside];
    _importBtn = [self _button:@"谱" frame:CGRectMake(pad + 2*(bw+gap), btnY, bw, btnH)];
    [_importBtn addTarget:self action:@selector(_importTapped) forControlEvents:UIControlEventTouchUpInside];
    _calibrateBtn = [self _button:@"校" frame:CGRectMake(pad + 3*(bw+gap), btnY, bw, btnH)];
    [_calibrateBtn addTarget:self action:@selector(_calibrateTapped) forControlEvents:UIControlEventTouchUpInside];
    _selfTestBtn = [self _button:@"测" frame:CGRectMake(pad + 4*(bw+gap), btnY, bw, btnH)];
    [_selfTestBtn addTarget:self action:@selector(_selfTestTapped) forControlEvents:UIControlEventTouchUpInside];

    _speedLabel = [[UILabel alloc] initWithFrame:CGRectMake(pad, 116, 70, 18)];
    _speedLabel.text = @"速度 1.00x";
    _speedLabel.textColor = [UIColor whiteColor];
    _speedLabel.font = [UIFont systemFontOfSize:11];
    [self addSubview:_speedLabel];

    _speedSlider = [[UISlider alloc] initWithFrame:CGRectMake(pad + 76, 116, w - 2*pad - 76, 18)];
    _speedSlider.minimumValue = 0.25;
    _speedSlider.maximumValue = 4.0;
    _speedSlider.value = 1.0;
    [_speedSlider addTarget:self action:@selector(_speedChanged:) forControlEvents:UIControlEventValueChanged];
    [self addSubview:_speedSlider];

    _toastLabel = [[UILabel alloc] initWithFrame:CGRectMake(pad, 142, w - 2*pad, 40)];
    _toastLabel.textColor = [UIColor yellowColor];
    _toastLabel.font = [UIFont systemFontOfSize:11];
    _toastLabel.numberOfLines = 0;
    _toastLabel.alpha = 0;
    [self addSubview:_toastLabel];
}

- (UIButton *)_button:(NSString *)text frame:(CGRect)frame {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = frame;
    [b setTitle:text forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    // 兼容 iOS 11/12（无 systemBlueColor）
    b.backgroundColor = [UIColor colorWithRed:0.0 green:0.478 blue:1.0 alpha:0.8];
    b.layer.cornerRadius = 6;
    [self addSubview:b];
    return b;
}

- (void)_addDragGesture {
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(_drag:)];
    [self addGestureRecognizer:pan];
}

- (void)_drag:(UIPanGestureRecognizer *)g {
    CGPoint t = [g translationInView:self.superview];
    CGPoint c = self.center;
    c.x += t.x; c.y += t.y;
    // 限制在屏幕内
    CGSize s = self.superview.bounds.size;
    c.x = MIN(MAX(c.x, self.bounds.size.width/2), s.width - self.bounds.size.width/2);
    c.y = MIN(MAX(c.y, self.bounds.size.height/2), s.height - self.bounds.size.height/2);
    self.center = c;
    [g setTranslation:CGPointZero inView:self.superview];
}

#pragma mark - 交互

- (void)_playPauseTapped { if (self.onPlayPause) self.onPlayPause(); }
- (void)_stopTapped      { if (self.onStop) self.onStop(); }
- (void)_importTapped    { if (self.onImport) self.onImport(); }
- (void)_calibrateTapped { if (self.onCalibrate) self.onCalibrate(); }
- (void)_selfTestTapped  { if (self.onSelfTest) self.onSelfTest(); }
- (void)_speedChanged:(UISlider *)s {
    _speedLabel.text = [NSString stringWithFormat:@"速度 %.2fx", s.value];
    if (self.onSpeedChanged) self.onSpeedChanged(s.value);
}

#pragma mark - 状态更新

- (void)setTitle:(NSString *)title { _titleLabel.text = [NSString stringWithFormat:@"SkyAutoPlay · %@", title]; }
- (void)setProgress:(double)progress { _progressView.progress = MIN(MAX(progress, 0), 1); }

- (void)setState:(SAPPlayState)state {
    switch (state) {
        case SAPPlayStatePlaying:  _statusLabel.text = @"状态：演奏中"; [_playPauseBtn setTitle:@"⏸" forState:UIControlStateNormal]; break;
        case SAPPlayStatePaused:   _statusLabel.text = @"状态：已暂停"; [_playPauseBtn setTitle:@"▶" forState:UIControlStateNormal]; break;
        case SAPPlayStateFinished: _statusLabel.text = @"状态：演奏完成"; [_playPauseBtn setTitle:@"▶" forState:UIControlStateNormal]; break;
        default:                   _statusLabel.text = @"状态：待机"; [_playPauseBtn setTitle:@"▶" forState:UIControlStateNormal]; break;
    }
}

- (void)setSpeed:(double)speed {
    _speedSlider.value = speed;
    _speedLabel.text = [NSString stringWithFormat:@"速度 %.2fx", speed];
}

- (void)showMessage:(NSString *)message {
    _toastLabel.text = message;
    _toastLabel.alpha = 1;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(_hideToast) object:nil];
    [self performSelector:@selector(_hideToast) withObject:nil afterDelay:2.5];
}

- (void)_hideToast {
    [UIView animateWithDuration:0.3 animations:^{ _toastLabel.alpha = 0; }];
}

- (void)clampToSuperview {
    UIView *sv = self.superview;
    if (!sv) return;
    CGRect sb = sv.bounds;
    CGRect f = self.frame;
    if (f.size.width > sb.size.width - 16) f.size.width = MAX(sb.size.width - 16, 120);
    if (f.size.height > sb.size.height - 16) f.size.height = MAX(sb.size.height - 16, 80);
    f.origin.x = MIN(MAX(f.origin.x, 8), MAX(8, sb.size.width - f.size.width - 8));
    f.origin.y = MIN(MAX(f.origin.y, 8), MAX(8, sb.size.height - f.size.height - 8));
    self.frame = f;
}

- (void)show { self.hidden = NO; }
- (void)hide { self.hidden = YES; }

@end
