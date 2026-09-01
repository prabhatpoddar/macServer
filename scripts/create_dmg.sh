#!/bin/bash
set -e

APP_NAME="ServerCTL"
APP_BUNDLE="${APP_NAME}.app"
DMG_NAME="${APP_NAME}.dmg"
STAGING_DIR=".dmg_staging"

echo "==> Preparing DMG packaging for ${APP_NAME}..."

# Build app bundle if it doesn't exist
if [ ! -d "${APP_BUNDLE}" ]; then
    echo "==> App bundle not found. Building app bundle..."
    make app
fi

# Clean previous staging and dmg
rm -rf "${STAGING_DIR}" "${DMG_NAME}"
mkdir -p "${STAGING_DIR}"

echo "==> Copying ${APP_BUNDLE} to staging directory..."
cp -R "${APP_BUNDLE}" "${STAGING_DIR}/"

echo "==> Creating link to /Applications..."
ln -s /Applications "${STAGING_DIR}/Applications"

# Check if create-dmg command is installed
if command -v create-dmg &> /dev/null; then
    echo "==> Using create-dmg for styled disk image..."
    create-dmg \
        --volname "${APP_NAME}" \
        --volicon "${APP_BUNDLE}/Contents/Resources/AppIcon.icns" \
        --window-pos 200 120 \
        --window-size 600 400 \
        --icon-size 100 \
        --icon "${APP_BUNDLE}" 140 190 \
        --hide-extension "${APP_BUNDLE}" \
        --app-drop-link 460 190 \
        "${DMG_NAME}" \
        "${STAGING_DIR}/" || {
            echo "==> create-dmg failed or exited with warnings. Falling back to hdiutil..."
            rm -f "${DMG_NAME}"
            hdiutil create -volname "${APP_NAME}" -srcfolder "${STAGING_DIR}" -ov -format UDZO "${DMG_NAME}"
        }
else
    echo "==> create-dmg tool not found. Using standard macOS hdiutil..."
    hdiutil create -volname "${APP_NAME}" -srcfolder "${STAGING_DIR}" -ov -format UDZO "${DMG_NAME}"
fi

echo "==> Cleaning up staging directory..."
rm -rf "${STAGING_DIR}"

echo "==> Successfully created ${DMG_NAME}!"
