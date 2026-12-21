# SkyAutoPlay — Theos Makefile
TARGET := iphone:clang:latest:11.0
ARCHS := arm64

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = SkyAutoPlay

# 全部实现源文件
SkyAutoPlay_FILES = SkyAutoPlay.xm SAPController.m SAPScheduler.m SAPTouchInjector.m SAPFloatingPanel.m SAPModels.m SAPParser.m

# ARC + 静默未用参数（回调 block 常见）
SkyAutoPlay_CFLAGS = -fobjc-arc -Wno-unused-parameter
SkyAutoPlay_FRAMEWORKS = UIKit QuartzCore Foundation

include $(THEOS_MAKE_PATH)/tweak.mk

after-install::
	install.exec "killall -9 'Sky' 2>/dev/null || true"
