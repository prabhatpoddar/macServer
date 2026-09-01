#!/bin/bash
set -e

APP_NAME="ServerCTL"
APP_BUNDLE="${APP_NAME}.app"
PKG_NAME="${APP_NAME}.pkg"
STAGING_DIR=".pkg_staging"

echo "==> Preparing macOS PKG installer package for ${APP_NAME}..."

# Build app bundle if it doesn't exist
if [ ! -d "${APP_BUNDLE}" ]; then
    echo "==> App bundle not found. Building app bundle..."
    make app
fi

# Clean previous staging and pkg
rm -rf "${STAGING_DIR}" "${PKG_NAME}"
mkdir -p "${STAGING_DIR}"

echo "==> Building component package using pkgbuild..."
pkgbuild --root "${APP_BUNDLE}" \
         --install-location "/Applications/${APP_BUNDLE}" \
         --identifier "dev.spacetotech.serverctl" \
         --version "1.0.1" \
         "${STAGING_DIR}/component.pkg"

echo "==> Packaging final macOS Installer Package using productbuild..."
productbuild --package "${STAGING_DIR}/component.pkg" \
             "${PKG_NAME}"

echo "==> Cleaning up staging directory..."
rm -rf "${STAGING_DIR}"

echo "==> Successfully created ${PKG_NAME}!"
