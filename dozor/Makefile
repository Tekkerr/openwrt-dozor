include $(TOPDIR)/rules.mk

PKG_NAME:=dozor
PKG_VERSION:=0.1.0
PKG_RELEASE:=1
PKG_ARCH:=all
PKG_LICENSE:=AGPL-3.0-only
PKG_MAINTAINER:=Tekkerr <https://github.com/Tekkerr>
PKG_LICENSE_FILES:=LICENSE

include $(INCLUDE_DIR)/package.mk

define Package/dozor
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Lightweight 24/7 VPS and proxy transport monitor
  URL:=https://github.com/Tekkerr/openwrt-dozor
  PKGARCH:=all
  DEPENDS:=+jq +curl +ca-bundle
endef

define Package/dozor/description
  Passive 24/7 VPS and proxy transport availability monitor for OpenWrt routers.
  Tests VLESS-Reality, VLESS-XHTTP, Hysteria2, Trojan, Shadowsocks, AmneziaWG,
  and WireGuard independently without altering system routing, using randomized
  40-95 KB payload probes to detect DPI/TSPU 16 KB blocks and silent drops.
endef

define Package/dozor/conffiles
/etc/dozor/settings.conf
/etc/dozor/targets.conf
endef

define Build/Compile
	true
endef

define Package/dozor/install
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/etc/init.d/dozor $(1)/etc/init.d/dozor

	$(INSTALL_DIR) $(1)/etc/dozor
	$(INSTALL_CONF) ./files/etc/dozor/settings.conf $(1)/etc/dozor/settings.conf
	$(INSTALL_CONF) ./files/etc/dozor/targets.conf $(1)/etc/dozor/targets.conf

	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) ./files/usr/bin/dozor $(1)/usr/bin/dozor

	$(INSTALL_DIR) $(1)/usr/lib/dozor
	$(INSTALL_DATA) ./files/usr/lib/dozor/common.sh $(1)/usr/lib/dozor/common.sh
	$(INSTALL_DATA) ./files/usr/lib/dozor/parser.sh $(1)/usr/lib/dozor/parser.sh
	$(INSTALL_DATA) ./files/usr/lib/dozor/engines.sh $(1)/usr/lib/dozor/engines.sh
	$(INSTALL_DATA) ./files/usr/lib/dozor/probes.sh $(1)/usr/lib/dozor/probes.sh
	$(INSTALL_DATA) ./files/usr/lib/dozor/report.sh $(1)/usr/lib/dozor/report.sh
endef

define Package/dozor/postinst
#!/bin/sh
if [ -z "$${IPKG_INSTROOT}" ]; then
	/etc/init.d/dozor enable >/dev/null 2>&1 || true
	/etc/init.d/dozor restart >/dev/null 2>&1 || true
fi
exit 0
endef

define Package/dozor/prerm
#!/bin/sh
if [ -z "$${IPKG_INSTROOT}" ]; then
	/etc/init.d/dozor stop >/dev/null 2>&1 || true
	/etc/init.d/dozor disable >/dev/null 2>&1 || true
fi
exit 0
endef

define Package/dozor/postrm
#!/bin/sh
if [ -z "$${IPKG_INSTROOT}" ]; then
	rm -rf /tmp/dozor /etc/dozor/data /tmp/lock/procd_dozor.lock
fi
exit 0
endef

$(eval $(call BuildPackage,dozor))
