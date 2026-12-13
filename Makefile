TARGET := iphone:clang:latest:15.0
INSTALL_TARGET_PROCESSES = Telegram
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = LiquidGram

LiquidGram_FILES = \
	Sources/Core/LGTLCore.c \
	Sources/Core/LGSideloadFix.m \
	Sources/Core/LGConfig.m \
	Sources/Core/LGMessageVault.m \
	Sources/Core/LGMTProtoInterceptor.m \
	Sources/Theme/LGMaterialYouPalette.m \
	Sources/Theme/LGLiquidGlassView.m \
	Sources/UI/LGBubbleStatusBadgeView.m \
	Sources/UI/LGEditHistorySheet.m \
	Sources/UI/LGSettingsViewController.m \
	Sources/Hooks/LGSwiftBridge.swift \
	Sources/Hooks/LGRuntimeHooks.m

LiquidGram_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -ISources
LiquidGram_SWIFTFLAGS = -O
LiquidGram_FRAMEWORKS = UIKit Foundation Security QuartzCore CoreGraphics
LiquidGram_LIBRARIES = sqlite3
LiquidGram_USE_SUBSTRATE = 0

include $(THEOS_MAKE_PATH)/tweak.mk
