PORTNAME=	freebsd-x-kmod
# The kernel it is built for comes first: a kernel upgrade needs a rebuild,
# and the version shows it. update.sh sets the commit and its date.
XDRM_DATE=	202612250457
PORTVERSION=	0.1.${OSVERSION}.${XDRM_DATE}
DISTVERSION=	0.1.${XDRM_DATE}
CATEGORIES=	graphics

MAINTAINER=	freebsd-x@users.noreply.github.com
COMMENT=	xdrm: FreeBSD-X's DRM framework and display drivers
WWW=		https://github.com/freebsd-x/xdrm

LICENSE=	BSD2CLAUSE
LICENSE_FILE=	${WRKSRC}/LICENSE

ONLY_FOR_ARCHS=	amd64
ONLY_FOR_ARCHS_REASON=	only developed and tested on amd64

USES=		kmod uidfix
USE_GITHUB=	yes
GH_ACCOUNT=	freebsd-x
GH_PROJECT=	xdrm
GH_TAGNAME=	8246ea09b582

MODULES=	xdrm xdrm_fb xdrm_intel
PLIST_FILES=	${MODULES:S,^,${KMODDIR}/,:S,$,.ko,}

do-install:
	${MKDIR} ${STAGEDIR}${KMODDIR}
.for m in ${MODULES}
	${INSTALL_KLD} ${WRKSRC}/modules/${m}/${m}.ko ${STAGEDIR}${KMODDIR}
.endfor

.include <bsd.port.mk>
