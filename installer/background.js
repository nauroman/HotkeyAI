// The app icon in the lower left of the Installer window, centered in its sidebar (182 pt wide) and resting on
// the text pane's lower border (about 50 pt above the bottom). Run by sips -j (scripts/build-installer.sh).
const sidebarWidth = 182;
const textPaneBottom = 50;
const iconSize = 128;
const iconBottomPadding = 12; // transparent margin below the icon's shape at 128 pt
const canvas = new Canvas(sidebarWidth, iconSize + textPaneBottom - iconBottomPadding);
canvas.drawImage(sips.images[0], (sidebarWidth - iconSize) / 2, 0, iconSize, iconSize);
new Output(canvas, sips.outputPath, "png").addToQueue();
