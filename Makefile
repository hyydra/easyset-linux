# easyset linux: generic install (any Linux), .deb and tarball
PREFIX  ?= /usr
DESTDIR ?=
VERSION := $(shell cat VERSION)
SHARE   := $(DESTDIR)$(PREFIX)/share/easyset

.PHONY: install uninstall deb tarball icons apt-repo test clean

install:
	install -d $(SHARE) $(DESTDIR)$(PREFIX)/bin $(DESTDIR)/etc/easyset $(DESTDIR)/etc/xdg/autostart $(DESTDIR)/usr/share/polkit-1/actions $(DESTDIR)/usr/share/xsessions $(DESTDIR)/etc/lightdm/lightdm.conf.d
	cp -a install.sh VERSION README.md desktop hardware safety $(SHARE)/
	install -m 755 packaging/easyset $(DESTDIR)$(PREFIX)/bin/easyset
	ln -sf easyset $(DESTDIR)$(PREFIX)/bin/easylinux
	install -m 755 packaging/easyset-user-setup $(DESTDIR)$(PREFIX)/bin/easyset-user-setup
	install -m 755 packaging/easyset-session $(DESTDIR)$(PREFIX)/bin/easyset-session
	sed 's|@PREFIX@|$(PREFIX)|' packaging/org.easyset.policy.in > $(DESTDIR)/usr/share/polkit-1/actions/org.easyset.policy
	chmod 644 $(DESTDIR)/usr/share/polkit-1/actions/org.easyset.policy
	sed 's|@PREFIX@|$(PREFIX)|' packaging/easyset-user.desktop > $(DESTDIR)/etc/xdg/autostart/easyset-user.desktop
	chmod 644 $(DESTDIR)/etc/xdg/autostart/easyset-user.desktop
	sed 's|@PREFIX@|$(PREFIX)|g' packaging/easyset.desktop > $(DESTDIR)/usr/share/xsessions/easyset.desktop
	chmod 644 $(DESTDIR)/usr/share/xsessions/easyset.desktop
	[ -e $(DESTDIR)/etc/easyset/easyset.conf ] || install -m 644 packaging/easyset.conf $(DESTDIR)/etc/easyset/easyset.conf
	[ -e $(DESTDIR)/etc/lightdm/lightdm.conf.d/90-easyset.conf ] || install -m 644 packaging/90-easyset.conf $(DESTDIR)/etc/lightdm/lightdm.conf.d/90-easyset.conf
	@echo "Installed. Apply the system settings with: sudo easyset --system   (per-user ones apply at next login)"

uninstall:
	rm -rf $(SHARE)
	rm -f $(DESTDIR)$(PREFIX)/bin/easyset $(DESTDIR)$(PREFIX)/bin/easylinux $(DESTDIR)$(PREFIX)/bin/easyset-user-setup $(DESTDIR)$(PREFIX)/bin/easyset-session
	rm -f $(DESTDIR)/etc/xdg/autostart/easyset-user.desktop $(DESTDIR)/usr/share/polkit-1/actions/org.easyset.policy $(DESTDIR)/usr/share/xsessions/easyset.desktop $(DESTDIR)/etc/lightdm/lightdm.conf.d/90-easyset.conf

test:
	bash tests/run.sh

deb:
	bash packaging/build-deb.sh

icons:
	bash packaging/build-icons.sh

tarball:
	mkdir -p dist
	git archive --format=tar.gz --prefix=easyset-$(VERSION)/ -o dist/easyset-$(VERSION).tar.gz HEAD

apt-repo: deb
	bash packaging/apt/build-repo.sh apt-repo

clean:
	rm -rf dist apt-repo
