TARGET := iphone:clang:latest:16.0
INSTALL_TARGET_PROCESSES = Telegram
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = LiquidGram

LiquidGram_FILES = \
	$(shell find Vendor/ExpressiveUI/Sources/ExpressiveUI -name '*.swift') \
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
	Sources/UI/LGExpressiveStudio.swift \
	Sources/Hooks/LGRuntimeHooks.m

LiquidGram_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -ISources
LiquidGram_SWIFTFLAGS = -O -import-objc-header Sources/UI/LGExpressiveBridgeHeader.h
LiquidGram_FRAMEWORKS = UIKit SwiftUI Foundation Security QuartzCore CoreGraphics
LiquidGram_LIBRARIES = sqlite3
LiquidGram_USE_SUBSTRATE = 0

include $(THEOS_MAKE_PATH)/tweak.mk
