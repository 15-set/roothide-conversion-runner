export THEOS_PACKAGE_SCHEME ?= roothide

TARGET := iphone:clang:latest:15.0
ARCHS := arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME := AutoVPNKingSupport
AutoVPNKingSupport_FILES := SupportV3.m
AutoVPNKingSupport_CFLAGS := -fobjc-arc
AutoVPNKingSupport_FRAMEWORKS := Foundation
AutoVPNKingSupport_LIBRARIES := substrate roothide

include $(THEOS)/makefiles/tweak.mk
