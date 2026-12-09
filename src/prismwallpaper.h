#pragma once

#include <QString>
#include <QVector2D>
#include <QVector3D>
#include <array>
#include <QList>

// Omagami's live wallpaper: Prism, the Omagami mark, as a clear glass stone
// you can spin, lit by one of five lights (share/wallpaper/prism.frag).
//
//   omagami --wallpaper                 run it, one surface behind the windows on every screen
//   omagami --wallpaper-render <light> <out.png> [width height yaw pitch]
//                                       render a still (the theme's backgrounds are these)
//   omagami --mark-render [dir]         render the mark's turntable sheets, one per light
//   omagami --mark-icon <light|restore> the app's launcher icon as the glass in a light, or the original
//
// The mark sheets: Prism alone, in each light, at kMarkFrames steps of one
// turn (kMarkColumns to a row, kMarkSize pixels square, premultiplied alpha),
// in ~/.local/state/omagami/mark/<light>.png. The wallpaper renders them when
// it starts, if they are missing or from another shader, and only then
// publishes its light; the app then shows the frame for the mark's
// turn (GlassMark.qml), so the mark is the wallpaper's own glass.
//
// It runs while the current Omarchy theme carries an `omagami-wallpaper` file,
// and the light follows the theme's current background: a background named
// after a light (1-dark-side.png, 2-studio.png, ...) selects it, so Omarchy's
// own background switching switches the light, and the stills stand in for it
// on the lock screen and before it starts.
namespace PrismScene {

constexpr float kCameraZ = 6.0f;
constexpr float kFocal = 2.6f;
constexpr float kWorldPerScreen = kCameraZ / kFocal;

enum Light { DarkSide = 0, Studio, Aurora, Ember, Neon, LightCount };
QString lightName(int light);
// The light a background file selects, or DarkSide when it names none.
int lightForBackground(const QString &path);

struct Plane {
    QVector3D normal; // outward
    float offset;
};
// The stone's faces and the corners that can catch the light, in stone space.
const QList<Plane> &planes();
const QList<QVector3D> &sparkCorners();

using Rotation = std::array<float, 9>; // row-major
Rotation rotation(float yaw, float pitch);
QVector3D rotate(const Rotation &r, const QVector3D &v);
QVector3D rotateBack(const Rotation &r, const QVector3D &v);
QVector2D project(const QVector3D &world);

// Where the stone sits and where the Dark Side's beam comes from, in screen
// units (height 1, origin at the centre) for a screen of the given aspect.
QVector2D stoneCentre();
QVector2D beamSource(float aspect);

bool hitStone(const QVector3D &origin, const QVector3D &direction, float *tIn = nullptr, int *faceIn = nullptr);
// Whether the stone covers the screen point (screen units), for the given pose.
bool coversPoint(const Rotation &r, const QVector2D &screen);

struct BeamPath {
    bool hit = false;
    QVector2D entry;      // screen units
    QVector2D exit;
    QVector2D fanRed;     // screen directions of the spectrum's two edges
    QVector2D fanViolet;
};
// The beam traced through the stone: refracted in, bounced inside (total
// internal reflection included) and refracted out, once for red and once
// for violet, so the spectrum's position and spread follow the stone.
BeamPath traceBeam(const Rotation &r, float aspect);

} // namespace PrismScene

constexpr int kMarkFrames = 720;
constexpr int kMarkColumns = 36;
constexpr int kMarkSize = 64;

int runPrismWallpaper(int argc, char **argv);
int renderPrismMarks(int argc, char **argv);
int renderPrismIcon(int argc, char **argv);
int renderPrismStill(int argc, char **argv);
