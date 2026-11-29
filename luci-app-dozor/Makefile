include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-dozor
PKG_VERSION:=0.1.1
PKG_RELEASE:=1
PKG_ARCH:=all
PKG_LICENSE:=AGPL-3.0-only
PKG_MAINTAINER:=Tekkerr <https://github.com/Tekkerr>

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-dozor
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=LuCI support for DoZor
  URL:=https://github.com/Tekkerr/openwrt-dozor
  PKGARCH:=all
  DEPENDS:=+dozor +luci-base
endef

define Package/luci-app-dozor/description
  LuCI web interface for DoZor 24/7 VPS and proxy transport monitor
  with interactive latency charts, uptime heatbars, link/subscription import,
  and AmneziaWG support.
endef

define Build/Compile
	true
endef

define Package/luci-app-dozor/install
	$(INSTALL_DIR) $(1)/www/luci-static/resources/view/dozor
	$(INSTALL_DATA) ./htdocs/luci-static/resources/view/dozor/dashboard.js $(1)/www/luci-static/resources/view/dozor/dashboard.js

	$(INSTALL_DIR) $(1)/usr/share/luci/menu.d
	$(INSTALL_DATA) ./root/usr/share/luci/menu.d/luci-app-dozor.json $(1)/usr/share/luci/menu.d/luci-app-dozor.json

	$(INSTALL_DIR) $(1)/usr/share/rpcd/acl.d
	$(INSTALL_DATA) ./root/usr/share/rpcd/acl.d/luci-app-dozor.json $(1)/usr/share/rpcd/acl.d/luci-app-dozor.json
endef

define Package/luci-app-dozor/postinst
#!/bin/sh
if [ -z "$${IPKG_INSTROOT}" ]; then
	rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache
	/etc/init.d/rpcd reload >/dev/null 2>&1 || true
fi
exit 0
endef

define Package/luci-app-dozor/postrm
#!/bin/sh
if [ -z "$${IPKG_INSTROOT}" ]; then
	rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache
	/etc/init.d/rpcd reload >/dev/null 2>&1 || true
fi
exit 0
endef

$(eval $(call BuildPackage,luci-app-dozor))
