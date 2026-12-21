//
//  SAPController.m
//  SkyAutoPlay
//

#import "SAPController.h"
#import "SAPParser.h"

@interface SAPController () <UIDocumentPickerDelegate>
@property (nonatomic, strong) SAPScheduler *scheduler;
@property (nonatomic, strong) SAPTouchInjector *injector;
@property (nonatomic, strong) SAPFloatingPanel *panel;
@property (nonatomic, strong) SAPScore *score;
@property (nonatomic, strong) UIWindow *panelWindow;
@property (nonatomic, assign) NSInteger calibrationStep; // 0 未校准, 1 等待最低音, 2 等待最高音
@property (nonatomic, assign) CGFloat calibLeftX;
@property (nonatomic, assign) NSInteger calibBasePitch;
@property (nonatomic, assign) NSInteger calibKeyCount;

// 自测（dry-run）状态
@property (nonatomic, assign) BOOL dryRun;        // YES 时只记录、不注入触摸
@property (nonatomic, assign) BOOL inSelfTest;
@property (nonatomic, assign) NSInteger testEvents;
@property (nonatomic, assign) double testSumLate;
@property (nonatomic, assign) double testMaxLate;
@property (nonatomic, assign) NSTimeInterval testStartReal;

// 屏幕方向（坐标失效检测）
@property (nonatomic, assign) UIInterfaceOrientation lastOrientation;
@end

@implementation SAPController

+ (instancetype)shared {
    static SAPController *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [[self alloc] init]; });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _scheduler = [SAPScheduler new];
        _injector  = [SAPTouchInjector new];
        _calibrationStep = 0;
        _calibBasePitch = 60;
        _calibKeyCount = 15;
        _lastOrientation = [UIApplication sharedApplication].statusBarOrientation;
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(_orientationChanged:)
                                                     name:UIApplicationDidChangeStatusBarOrientationNotification
                                                   object:nil];
        [self _wireCallbacks];
        [self _loadCalibration];
    }
    return self;
}

#pragma mark - 连接各模块

- (void)_wireCallbacks {
    __weak typeof(self) weak = self;

    // 调度器 → 注入器（自测 dry-run 时只记录、不注入）
    self.scheduler.onNoteOn  = ^(NSInteger pitch, NSInteger velocity){
        if (weak.dryRun) { NSLog(@"[SkyAutoPlay][dry] ON %ld", (long)pitch); return; }
        [weak.injector noteOn:pitch velocity:velocity];
    };
    self.scheduler.onNoteOff = ^(NSInteger pitch){
        if (weak.dryRun) { NSLog(@"[SkyAutoPlay][dry] OFF %ld", (long)pitch); return; }
        [weak.injector noteOff:pitch];
    };
    self.scheduler.onProgress = ^(double progress, NSInteger tick){
        [weak.panel setProgress:progress];
    };
    self.scheduler.onStateChange = ^(SAPPlayState s){
        [weak.panel setState:s];
        if (s == SAPPlayStateFinished && weak.inSelfTest) [weak _finishSelfTest];
    };
    self.scheduler.onError = ^(NSString *msg){
        [weak.panel showMessage:msg];
    };
    self.scheduler.onTimingSample = ^(NSInteger pitch, BOOL isOn, NSTimeInterval lateness){
        if (!weak.inSelfTest) return;
        weak.testEvents++;
        weak.testSumLate += lateness;
        if (lateness > weak.testMaxLate) weak.testMaxLate = lateness;
    };

    // 面板 → 控制器
    self.panel.onPlayPause = ^{ [weak _togglePlayPause]; };
    self.panel.onStop      = ^{ [weak.scheduler stop]; [weak.injector releaseAll]; };
    self.panel.onImport    = ^{ [weak _importTapped]; };
    self.panel.onCalibrate = ^{ [weak _beginCalibration]; };
    self.panel.onSelfTest  = ^{ [weak _runSelfTest]; };
    self.panel.onSpeedChanged = ^(double speed){ [weak.scheduler setSpeed:speed]; };
}

#pragma mark - 面板安装（权限：注入环境检查）

- (void)installPanel {
    UIWindow *key = [self _keyWindow];
    if (!key) {
        // 注入环境/窗口异常：无法挂载面板
        NSLog(@"[SkyAutoPlay] 未找到可用窗口，面板未挂载（未越狱或注入失败？）");
        return;
    }
    if (self.panel && self.panel.superview == key) return;

    if (!self.panel) {
        self.panel = [[SAPFloatingPanel alloc] initWithFrame:CGRectMake(16, 100, 260, 190)];
        // 面板此时才创建，必须重新绑定回调（init 时 panel 为 nil，绑定无效）
        [self _wireCallbacks];
    }
    [key addSubview:self.panel];
    [self.panel clampToSuperview];
    [self.panel show];

    // 首次使用：说明使用边界（权限/边界告知）
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if (![ud boolForKey:@"sap_boundary_shown"]) {
        [ud setBool:YES forKey:@"sap_boundary_shown"];
        [self _showBoundaryAlertOn:key];
    }
}

- (void)_showBoundaryAlertOn:(UIWindow *)window {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"SkyAutoPlay 使用说明"
        message:@"本功能仅用于个人练习与演奏辅助。\n\n1) 需在越狱且已注入的环境中使用，否则无法驱动触摸。\n2) 多人联机场景请谨慎，过度自动化可能违反游戏规则。\n3) 导入曲谱需选择本地文件（选择即授权）。\n4) 首次使用请先完成琴键校准。\n\n请在设置中随时停用本 tweak。"
        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"我已知悉" style:UIAlertActionStyleDefault handler:nil]];
    UIViewController *root = window.rootViewController;
    if (root) [root presentViewController:ac animated:YES completion:nil];
}

#pragma mark - 播放控制

- (void)_togglePlayPause {
    if (self.inSelfTest) {
        [self.panel showMessage:@"自检进行中，请稍候…"];
        return;
    }
    if (!self.injector.ready) {
        [self.panel showMessage:@"未校准或游戏窗口不可用，请先校准琴键。"];
        return;
    }
    if (self.scheduler.state == SAPPlayStatePlaying) {
        [self.scheduler pause];
    } else if (self.scheduler.state == SAPPlayStatePaused) {
        [self.scheduler resume];
    } else {
        if (!self.score) {
            [self.panel showMessage:@"请先导入曲谱（点击“谱”）。"];
            return;
        }
        self.scheduler.score = self.score;
        [self.scheduler start];
    }
}

#pragma mark - 曲谱导入（权限：文件选择即授权）

- (void)_importTapped {
    UIWindow *key = [self _keyWindow];
    UIViewController *root = key.rootViewController;
    if (!root) { [self.panel showMessage:@"无法打开文件选择器。"]; return; }

    // 用 UTType 字符串声明，兼容 iOS 11–17，无需额外 framework
    UIDocumentPickerViewController *picker =
        [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.json", @"com.apple.midi", @"public.data"]
                                                               inMode:UIDocumentPickerModeImport];
    picker.delegate = self;
    [root presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (urls.count == 0) return;
    [self _loadScoreFromURL:urls[0]];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller { /* 用户取消，无操作 */ }

- (void)_loadScoreFromURL:(NSURL *)url {
    SAPParseResult *r = [SAPParser parseFileAtURL:url];
    if (!r.score) {
        [self.panel showMessage:r.errorMessage ?: @"曲谱导入失败。"];
        return;
    }
    self.score = r.score;
    self.scheduler.score = r.score;
    [self.scheduler stop];
    [self.panel setTitle:r.score.title];
    [self.panel setProgress:0];
    [self.panel showMessage:[NSString stringWithFormat:@"已载入《%@》，%lu 个音符。", r.score.title, (unsigned long)r.score.notes.count]];
}

#pragma mark - 校准

- (void)_beginCalibration {
    self.calibrating = YES;
    self.calibrationStep = 1;
    [self.panel showMessage:@"校准①：请轻点乐器上【最低音】琴键的中心。"];
}

- (void)handleRealTouchAtPoint:(CGPoint)point {
    if (!self.calibrating) return;
    if (self.calibrationStep == 1) {
        self.calibLeftX = point.x;
        self.calibrationStep = 2;
        [self.panel showMessage:@"校准②：请轻点【最高音】琴键的中心。"];
    } else if (self.calibrationStep == 2) {
        self.injector.keyLeftX = self.calibLeftX;
        self.injector.keyRightX = point.x;
        self.injector.keyY = point.y;
        self.injector.basePitch = self.calibBasePitch;
        self.injector.keyCount = self.calibKeyCount;
        self.injector.calibrated = YES;
        self.calibrating = NO;
        self.calibrationStep = 0;
        self.lastOrientation = [UIApplication sharedApplication].statusBarOrientation;
        [self _saveCalibration];
        [self.panel showMessage:@"校准完成，可以开始演奏。"];
    }
}

#pragma mark - 自测（dry-run）

- (void)_runSelfTest {
    if (self.inSelfTest || self.scheduler.state == SAPPlayStatePlaying) {
        [self.panel showMessage:@"正在演奏或自检中，请先停止。"];
        return;
    }
    if (!self.score) {
        self.score = [self _builtinScore];
        self.scheduler.score = self.score;
        [self.panel setTitle:self.score.title];
    }
    [self.scheduler stop];
    self.dryRun = YES;
    self.inSelfTest = YES;
    self.testEvents = 0;
    self.testSumLate = 0;
    self.testMaxLate = 0;
    self.testStartReal = CACurrentMediaTime();
    [self.scheduler setSpeed:1.0];
    self.scheduler.score = self.score;
    [self.panel setSpeed:1.0];
    [self.panel setProgress:0];
    [self.panel showMessage:@"自检中（不注入触摸，仅测时序）…"];
    [self.scheduler start];
}

- (void)_finishSelfTest {
    self.inSelfTest = NO;
    self.dryRun = NO;
    [self.panel setProgress:1.0];
    NSString *report = [self _selfTestReport];
    NSLog(@"[SkyAutoPlay][selftest]\n%@", report);
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"SkyAutoPlay 自检报告"
        message:report preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    UIViewController *root = [self _keyWindow].rootViewController;
    if (root) [root presentViewController:ac animated:YES completion:nil];
}

- (NSString *)_selfTestReport {
    UIDevice *d = [UIDevice currentDevice];
    UIWindow *w = [self _keyWindow];
    CGRect b = w ? w.bounds : CGRectZero;
    double avgMs = self.testEvents > 0 ? (self.testSumLate / self.testEvents) * 1000.0 : 0;
    double maxMs = self.testMaxLate * 1000.0;
    NSTimeInterval actual = CACurrentMediaTime() - self.testStartReal;
    NSTimeInterval total = [self.scheduler totalDuration];
    return [NSString stringWithFormat:
        @"设备：%@（%@）\niOS：%@\n窗口：%.0f×%.0f\n\n曲目：%@（%lu 音符）\n时序事件：%ld\n平均触发延迟：%.1f ms\n最大触发延迟：%.1f ms\n实际耗时：%.2f s（理论 %.2f s）\n\n注入可用：%@\n校准状态：%@",
        d.model, d.userInterfaceIdiom == UIUserInterfaceIdiomPad ? @"iPad" : @"iPhone",
        d.systemVersion, b.size.width, b.size.height,
        self.score.title ?: @"-", (unsigned long)self.score.notes.count,
        (long)self.testEvents, avgMs, maxMs, actual, total,
        self.injector.ready ? @"是" : @"否",
        self.injector.calibrated ? @"已校准" : @"未校准"];
}

- (SAPScore *)_builtinScore {
    SAPScore *s = [SAPScore new];
    s.title = @"小星星（内置）";
    s.ppq = 480;
    s.tempo = 120;
    NSArray<NSArray<NSNumber *> *> *seq = @[
        @[@60,@0], @[@60,@480], @[@67,@960], @[@67,@1440],
        @[@69,@1920], @[@69,@2400], @[@67,@2880],
        @[@65,@3840], @[@65,@4320], @[@64,@4800], @[@64,@5280],
        @[@62,@5760], @[@62,@6240], @[@60,@6720]
    ];
    NSMutableArray<SAPNote *> *notes = [NSMutableArray array];
    for (NSArray<NSNumber *> *p in seq) {
        NSInteger tick = p[1].integerValue;
        NSInteger dur = (tick == 2880 || tick == 6720) ? 960 : 480;
        [notes addObject:[[SAPNote alloc] initWithPitch:p[0].integerValue tick:tick duration:dur velocity:90]];
    }
    s.notes = notes;
    return s;
}

#pragma mark - 屏幕方向 / 面板布局

- (void)_orientationChanged:(NSNotification *)n {
    UIInterfaceOrientation cur = [UIApplication sharedApplication].statusBarOrientation;
    if (cur == self.lastOrientation) return;
    self.lastOrientation = cur;
    if (self.calibrating) return;
    if (self.injector.calibrated) {
        // 旋转后窗口坐标系改变，旧坐标失效
        self.injector.calibrated = NO;
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        [ud setBool:NO forKey:@"sap_calibrated"];
        [ud synchronize];
        [self.panel showMessage:@"屏幕方向变化，琴键坐标已失效，请重新校准。"];
    }
    [self _clampPanel];
}

- (void)_clampPanel {
    [self.panel clampToSuperview];
}

- (void)_loadCalibration {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    self.injector.calibrated = [ud boolForKey:@"sap_calibrated"];
    self.injector.keyLeftX = [ud doubleForKey:@"sap_leftx"];
    self.injector.keyRightX = [ud doubleForKey:@"sap_rightx"];
    self.injector.keyY = [ud doubleForKey:@"sap_y"];
    self.injector.basePitch = [ud integerForKey:@"sap_base"];
    self.injector.keyCount = [ud integerForKey:@"sap_count"] ?: 15;
}

- (void)_saveCalibration {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setBool:YES forKey:@"sap_calibrated"];
    [ud setDouble:self.injector.keyLeftX forKey:@"sap_leftx"];
    [ud setDouble:self.injector.keyRightX forKey:@"sap_rightx"];
    [ud setDouble:self.injector.keyY forKey:@"sap_y"];
    [ud setInteger:self.injector.basePitch forKey:@"sap_base"];
    [ud setInteger:self.injector.keyCount forKey:@"sap_count"];
    [ud synchronize];
}

#pragma mark - 工具

- (UIWindow *)_keyWindow {
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (scene.activationState == UISceneActivationStateForegroundActive &&
                [scene isKindOfClass:[UIWindowScene class]]) {
                for (UIWindow *w in ((UIWindowScene *)scene).windows) if (w.isKeyWindow) return w;
            }
        }
    }
    return [UIApplication sharedApplication].keyWindow;
}

@end
