#include <algorithm>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <regex>
#include <sstream>
#include <unordered_map>
#include <charconv>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>

#include <lua.hpp>

#include <hyprland/src/config/shared/complex/ComplexDataTypes.hpp>
#include <hyprland/src/desktop/state/LayerState.hpp>
#include <hyprland/src/desktop/state/WindowState.hpp>
#include <hyprland/src/desktop/view/LayerSurface.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/desktop/view/window/WindowPresentation.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/layout/LayoutManager.hpp>
#include <hyprland/src/layout/supplementary/DragController.hpp>
#include <hyprland/src/layout/target/Target.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/render/Renderer.hpp>
#include <hyprland/src/render/pass/BorderPassElement.hpp>
#include <hyprland/src/render/pass/RectPassElement.hpp>
#include <hyprland/src/render/pass/Pass.hpp>
#include <hyprland/src/render/pass/SurfacePassElement.hpp>
#include <hyprland/src/desktop/view/window/WindowMetadata.hpp>

namespace {
using Desktop::View::IGeometric;
using CustomEvent = Event::CEventBus::CCustomEvent;

constexpr std::string_view dropdownNamespace = "omagami-snap-dropdown";
constexpr std::string_view dragMotionEventName = "omagami.drag_motion";
constexpr std::string_view dragEndEventName = "omagami.drag_end";

struct MonitorZone {
    std::string name;
    CBox bounds;
    double usableLeft = 0.0;
    double usableRight = 0.0;
    bool sharedLeft = false;
    bool sharedRight = false;
};

struct SnapPreview {
    bool active = false;
    bool fadingOut = false;
    std::string monitorName;
    CBox globalBox;
    CBox monitorBox;
    int rounding = 8;
    float r = 0.48f;
    float g = 0.64f;
    float b = 0.97f;
    int edgeSide = 0; // 0 = left edge, 1 = right edge
    double cursorY = 0.0;
    double renderedCursorY = 0.0;
    bool animate = true;
    float fadeStartAlpha = 1.0f;
    std::chrono::steady_clock::time_point startedAt{};
    std::chrono::steady_clock::time_point fadeStartedAt{};
    std::chrono::steady_clock::time_point lastRenderAt{};
};

constexpr double edgeCursorZone = 3.0;
constexpr double sharedEdgeDwellSeconds = 0.20;

HANDLE pluginHandle = nullptr;
PHLWINDOWREF target;
bool dropdownSeenMapped = false;
int buttonOffset = 0;
int titlebarHeight = 0;

PHLWINDOWREF draggedWindow;
bool draggingMove = false;
SnapPreview snapPreview;
std::vector<MonitorZone> monitorZones;

bool dwellActive = false;
std::string dwellMonitor;
int dwellSide = -1;
std::chrono::steady_clock::time_point dwellStartedAt{};

SP<CustomEvent> dragMotionEvent;
SP<CustomEvent> dragEndEvent;

CHyprSignalListener beforeRender;
CHyprSignalListener renderStage;
CHyprSignalListener dragMotion;
CHyprSignalListener dragEnded;
CHyprSignalListener windowClosed;

CBox clampToMonitor(const CBox &box, const CBox &monitorBox) {
    if (monitorBox.w <= 0 || monitorBox.h <= 0)
        return box;
    const double x1 = std::max(box.x, monitorBox.x);
    const double y1 = std::max(box.y, monitorBox.y);
    const double x2 = std::min(box.x + box.w, monitorBox.x + monitorBox.w);
    const double y2 = std::min(box.y + box.h, monitorBox.y + monitorBox.h);
    if (x2 <= x1 || y2 <= y1)
        return {};
    return CBox{x1, y1, x2 - x1, y2 - y1};
}

void damagePreviewBox(const CBox &box, const CBox &monitorBox, bool skipFrameSchedule) {
    if (!g_pHyprRenderer || box.w <= 0 || box.h <= 0)
        return;
    const CBox clamped = clampToMonitor(box.copy().expand(40), monitorBox);
    if (clamped.w > 0 && clamped.h > 0)
        g_pHyprRenderer->damageBox(clamped, skipFrameSchedule);
}

void clearPreviewInternal(bool immediate = true) {
    if (!snapPreview.active)
        return;
    if (!immediate && snapPreview.animate) {
        if (!snapPreview.fadingOut) {
            const auto now = std::chrono::steady_clock::now();
            const double elapsed = std::max(0.0, std::chrono::duration<double>(now - snapPreview.startedAt).count());
            const double enterT = std::clamp(elapsed / 0.22, 0.0, 1.0);
            snapPreview.fadeStartAlpha = static_cast<float>(1.0 - std::pow(1.0 - enterT, 3.0));
            snapPreview.fadingOut = true;
            snapPreview.fadeStartedAt = now;
            damagePreviewBox(snapPreview.globalBox, snapPreview.monitorBox, false);
        }
        return;
    }
    const CBox previous = snapPreview.globalBox;
    const CBox previousMon = snapPreview.monitorBox;
    snapPreview.active = false;
    snapPreview.fadingOut = false;
    snapPreview.monitorName.clear();
    snapPreview.monitorBox = {};
    damagePreviewBox(previous, previousMon, false);
}

const MonitorZone *findMonitorZone(const std::string_view name) {
    for (const auto &zone : monitorZones)
        if (zone.name == name)
            return &zone;
    return nullptr;
}

const MonitorZone *findMonitorZoneAt(const Vector2D &cursor) {
    for (const auto &zone : monitorZones) {
        if (cursor.x >= zone.bounds.x && cursor.x <= zone.bounds.x + zone.bounds.w + 1.0
            && cursor.y >= zone.bounds.y && cursor.y <= zone.bounds.y + zone.bounds.h + 1.0)
            return &zone;
    }
    return nullptr;
}

int attach(lua_State *state) {
    if (!Desktop::windowState())
        return 0;
    std::size_t length = 0;
    const char *address = luaL_checklstring(state, 1, &length);
    const std::string_view text(address, length);
    const auto offset = luaL_checkinteger(state, 2);
    const auto height = luaL_checkinteger(state, 3);
    if (!text.starts_with("0x") || text.size() > 18 || offset < -4096 || offset > 4096
        || height < 1 || height > 512)
        return 0;

    std::uintptr_t id = 0;
    const auto end = text.data() + text.size();
    const auto result = std::from_chars(text.data() + 2, end, id, 16);
    if (result.ec != std::errc() || result.ptr != end || id == 0)
        return 0;

    for (const auto &window : Desktop::windowState()->windows()) {
        if (!window || reinterpret_cast<std::uintptr_t>(window.get()) != id || !window->mapped() || !window->isFloating())
            continue;
        target = window;
        dropdownSeenMapped = false;
        buttonOffset = static_cast<int>(offset);
        titlebarHeight = static_cast<int>(height);
        break;
    }
    return 0;
}

int setSnapPreview(lua_State *state) {
    std::size_t length = 0;
    const char *name = luaL_checklstring(state, 1, &length);
    const double x = luaL_checknumber(state, 2);
    const double y = luaL_checknumber(state, 3);
    const double width = luaL_checknumber(state, 4);
    const double height = luaL_checknumber(state, 5);
    const auto rounding = luaL_optinteger(state, 6, 8);
    const double r = luaL_optnumber(state, 7, 0.48);
    const double g = luaL_optnumber(state, 8, 0.64);
    const double b = luaL_optnumber(state, 9, 0.97);
    const auto edgeSide = luaL_optinteger(state, 10, 0);
    const double cursorY = luaL_optnumber(state, 11, y + height * 0.5);
    const bool animate = lua_gettop(state) < 12 || lua_toboolean(state, 12) != 0;

    if (length == 0 || length > 64 || !std::isfinite(x) || !std::isfinite(y)
        || !std::isfinite(width) || !std::isfinite(height) || width < 50 || height < 50
        || !std::isfinite(r) || !std::isfinite(g) || !std::isfinite(b) || !std::isfinite(cursorY)) {
        clearPreviewInternal();
        return 0;
    }

    const std::string monitorName(name, length);
    const CBox nextBox(x, y, width, height);
    const int nextRounding = static_cast<int>(std::clamp<lua_Integer>(rounding, 0, 64));
    const float nextR = static_cast<float>(std::clamp(r, 0.0, 1.0));
    const float nextG = static_cast<float>(std::clamp(g, 0.0, 1.0));
    const float nextB = static_cast<float>(std::clamp(b, 0.0, 1.0));
    const int nextEdge = edgeSide == 1 ? 1 : 0;

    const bool sameZone = snapPreview.active && !snapPreview.fadingOut
        && snapPreview.monitorName == monitorName
        && snapPreview.globalBox == nextBox && snapPreview.edgeSide == nextEdge;

    if (sameZone && snapPreview.rounding == nextRounding
        && snapPreview.r == nextR && snapPreview.g == nextG && snapPreview.b == nextB
        && snapPreview.animate == animate && std::abs(snapPreview.cursorY - cursorY) < 0.5)
        return 0;

    if (snapPreview.active && !sameZone)
        damagePreviewBox(snapPreview.globalBox, snapPreview.monitorBox, false);

    const auto now = std::chrono::steady_clock::now();
    if (!sameZone) {
        snapPreview.startedAt = now;
        snapPreview.lastRenderAt = now;
        snapPreview.renderedCursorY = cursorY;
    }

    const MonitorZone *zone = findMonitorZone(monitorName);
    snapPreview.active = true;
    snapPreview.fadingOut = false;
    snapPreview.monitorName = monitorName;
    snapPreview.globalBox = nextBox;
    snapPreview.monitorBox = zone ? zone->bounds : CBox{};
    snapPreview.rounding = nextRounding;
    snapPreview.r = nextR;
    snapPreview.g = nextG;
    snapPreview.b = nextB;
    snapPreview.edgeSide = nextEdge;
    snapPreview.cursorY = cursorY;
    snapPreview.animate = animate;
    damagePreviewBox(snapPreview.globalBox, snapPreview.monitorBox, false);
    return 0;
}

int clearSnapPreview(lua_State *) {
    clearPreviewInternal(true);
    return 0;
}

int setWindowGeom(lua_State *state) {
    if (!g_layoutManager) {
        lua_pushboolean(state, false);
        return 1;
    }
    std::size_t length = 0;
    const char *address = luaL_checklstring(state, 1, &length);
    const std::string_view text(address, length);
    const double x = luaL_checknumber(state, 2);
    const double y = luaL_checknumber(state, 3);
    const double width = luaL_checknumber(state, 4);
    const double height = luaL_checknumber(state, 5);
    if (!text.starts_with("0x") || text.size() > 18 || !std::isfinite(x) || !std::isfinite(y)
        || !std::isfinite(width) || !std::isfinite(height) || width < 50 || height < 50) {
        lua_pushboolean(state, false);
        return 1;
    }

    std::uintptr_t id = 0;
    const auto end = text.data() + text.size();
    const auto result = std::from_chars(text.data() + 2, end, id, 16);
    if (result.ec != std::errc() || result.ptr != end || !Desktop::windowState() || id == 0) {
        lua_pushboolean(state, false);
        return 1;
    }

    for (const auto &window : Desktop::windowState()->windows()) {
        if (!window || reinterpret_cast<std::uintptr_t>(window.get()) != id || !window->mapped() || !window->isFloating())
            continue;
        auto layoutTarget = window->layoutTarget();
        if (!layoutTarget)
            break;
        g_layoutManager->setTargetGeom(CBox{x, y, width, height}, layoutTarget);
        lua_pushboolean(state, true);
        return 1;
    }
    lua_pushboolean(state, false);
    return 1;
}

int windowExtents(lua_State *state) {
    std::size_t length = 0;
    const char *address = luaL_checklstring(state, 1, &length);
    const std::string_view text(address, length);
    if (!text.starts_with("0x") || text.size() > 18)
        return 0;

    std::uintptr_t id = 0;
    const auto end = text.data() + text.size();
    const auto result = std::from_chars(text.data() + 2, end, id, 16);
    if (result.ec != std::errc() || result.ptr != end || !Desktop::windowState() || id == 0)
        return 0;

    for (const auto &window : Desktop::windowState()->windows()) {
        if (!window || reinterpret_cast<std::uintptr_t>(window.get()) != id || !window->mapped())
            continue;
        const SBoxExtents ext = window->getFullWindowReservedArea();
        lua_pushnumber(state, ext.topLeft.x);
        lua_pushnumber(state, ext.topLeft.y);
        lua_pushnumber(state, ext.bottomRight.x);
        lua_pushnumber(state, ext.bottomRight.y);
        return 4;
    }
    return 0;
}

int setMonitorZones(lua_State *state) {
    luaL_checktype(state, 1, LUA_TTABLE);
    std::vector<MonitorZone> next;
    const lua_Integer count = luaL_len(state, 1);
    next.reserve(static_cast<std::size_t>(std::max<lua_Integer>(0, count)));
    for (lua_Integer i = 1; i <= count; ++i) {
        lua_rawgeti(state, 1, i);
        if (lua_istable(state, -1)) {
            MonitorZone zone;
            lua_getfield(state, -1, "name");
            std::size_t len = 0;
            const char *name = lua_tolstring(state, -1, &len);
            if (name && len > 0 && len <= 64)
                zone.name.assign(name, len);
            lua_pop(state, 1);

            auto readNum = [&](const char *field, double fallback = 0.0) {
                lua_getfield(state, -1, field);
                const double v = lua_isnumber(state, -1) ? lua_tonumber(state, -1) : fallback;
                lua_pop(state, 1);
                return v;
            };
            auto readBool = [&](const char *field) {
                lua_getfield(state, -1, field);
                const bool v = lua_toboolean(state, -1) != 0;
                lua_pop(state, 1);
                return v;
            };

            const double x = readNum("x");
            const double y = readNum("y");
            const double w = readNum("width");
            const double h = readNum("height");
            zone.bounds = CBox{x, y, w, h};
            zone.usableLeft = readNum("usable_left", x);
            zone.usableRight = readNum("usable_right", x + w);
            zone.sharedLeft = readBool("shared_left");
            zone.sharedRight = readBool("shared_right");
            if (!zone.name.empty() && w > 0 && h > 0)
                next.push_back(std::move(zone));
        }
        lua_pop(state, 1);
    }
    monitorZones = std::move(next);
    return 0;
}

int syncDragEvents(lua_State *) {
    if (!pluginHandle || !dragMotionEvent || !dragEndEvent)
        return 0;
    HyprlandAPI::removeEvent(pluginHandle, std::string(dragMotionEventName));
    HyprlandAPI::removeEvent(pluginHandle, std::string(dragEndEventName));
    HyprlandAPI::addEvent(pluginHandle, dragMotionEvent);
    HyprlandAPI::addEvent(pluginHandle, dragEndEvent);
    return 0;
}

void onDragMotion();

void alignDropdown(const PHLMONITOR &output) {
    if (dwellActive && draggingMove && !snapPreview.active) {
        const auto now = std::chrono::steady_clock::now();
        if (std::chrono::duration<double>(now - dwellStartedAt).count() >= sharedEdgeDwellSeconds)
            onDragMotion();
    }

    const auto window = target.lock();
    if (!window || !window->mapped() || !window->isFloating()) {
        if (dropdownSeenMapped || !window) {
            target.reset();
            dropdownSeenMapped = false;
        }
        return;
    }
    if (!output || !Desktop::layerState() || !g_pHyprRenderer)
        return;

    bool foundDropdown = false;
    for (const auto &layer : Desktop::layerState()->layers()) {
        if (!layer || !layer->mapped() || layer->m_namespace != dropdownNamespace)
            continue;
        foundDropdown = true;
        dropdownSeenMapped = true;
        if (layer->m_monitor.lock() != output)
            continue;

        const auto presentation = window->presentation().renderPresentation();
        const auto windowPosition = window->position(IGeometric::GEOMETRIC_CURRENT)
            + presentation.workspaceOffset + presentation.floatingOffset;
        const auto windowSize = window->size(IGeometric::GEOMETRIC_CURRENT);
        const auto origin = output->m_position;
        const auto extent = output->m_size;
        const auto size = layer->size(IGeometric::GEOMETRIC_CURRENT);
        if (size.x <= 0 || size.y <= 0 || size.x > extent.x || size.y > extent.y)
            return;

        const double rawRight = std::floor(windowPosition.x + buttonOffset + (buttonOffset < 0 ? windowSize.x : 0));
        const double right = std::clamp(rawRight, origin.x + 1.0, origin.x + extent.x);

        const auto &reserved = output->m_reservedArea;
        const double top = origin.y + reserved.top() + 6;
        const double bottom = origin.y + extent.y - reserved.bottom() - 6;
        double y = std::floor(windowPosition.y + 2);
        if (y + size.y > bottom)
            y = std::floor(windowPosition.y - titlebarHeight - size.y - 2);
        y = std::clamp(y, top, std::max(top, bottom - size.y));

        // The texture already exists. Move it in the same frame as the parent.
        const Vector2D wanted{std::max(origin.x, right - size.x), y};
        const auto old = layer->position(IGeometric::GEOMETRIC_CURRENT);
        if (wanted == old)
            return;
        g_pHyprRenderer->damageBox(CBox{old, size}, true);
        if (auto &anim = layer->positionAnimation())
            anim->setValueAndWarp(wanted);
        layer->m_position = wanted;
        layer->m_geometry.x = wanted.x;
        layer->m_geometry.y = wanted.y;
        g_pHyprRenderer->damageBox(CBox{wanted, size}, true);
        return;
    }
    if (dropdownSeenMapped && !foundDropdown) {
        target.reset();
        dropdownSeenMapped = false;
    }
}

void renderSnapPreview(const Event::SRenderStageEvent &event) {
    if (!snapPreview.active || !event.monitor || event.monitor->m_name != snapPreview.monitorName)
        return;

    const auto now = std::chrono::steady_clock::now();
    if (event.stage == RENDER_POST) {
        if (snapPreview.fadingOut) {
            const double fadeElapsed = std::max(0.0, std::chrono::duration<double>(now - snapPreview.fadeStartedAt).count());
            if (fadeElapsed >= 0.14) {
                clearPreviewInternal(true);
                return;
            }
            damagePreviewBox(snapPreview.globalBox, snapPreview.monitorBox, false);
            return;
        }
        if (snapPreview.animate)
            damagePreviewBox(snapPreview.globalBox, snapPreview.monitorBox, false);
        return;
    }

    if (event.stage != RENDER_POST_WINDOWS || !event.context)
        return;

    const auto &monitor = event.monitor;
    const double scale = monitor->m_scale > 0.F ? monitor->m_scale : 1.0;
    const CBox targetBox = snapPreview.globalBox.copy().translate(-monitor->m_position).scale(scale).round();
    if (targetBox.w <= 0 || targetBox.h <= 0)
        return;

    const double dt = std::clamp(std::chrono::duration<double>(now - snapPreview.lastRenderAt).count(), 0.0, 0.05);
    snapPreview.lastRenderAt = now;
    if (snapPreview.animate && dt > 0.0) {
        const double alphaY = 1.0 - std::exp(-dt * 18.0);
        snapPreview.renderedCursorY += (snapPreview.cursorY - snapPreview.renderedCursorY) * alphaY;
    } else {
        snapPreview.renderedCursorY = snapPreview.cursorY;
    }

    const double elapsed = snapPreview.animate
        ? std::max(0.0, std::chrono::duration<double>(now - snapPreview.startedAt).count())
        : 1.0;
    const double enterT = std::clamp(elapsed / 0.22, 0.0, 1.0);
    double expand = 1.0 - std::pow(1.0 - enterT, 3.0);
    float opacity = static_cast<float>(expand);

    if (snapPreview.fadingOut) {
        const double fadeT = std::clamp(std::chrono::duration<double>(now - snapPreview.fadeStartedAt).count() / 0.14, 0.0, 1.0);
        const double fadeOut = 1.0 - fadeT * fadeT;
        opacity = snapPreview.fadeStartAlpha * static_cast<float>(fadeOut);
        expand = 0.92 + 0.08 * fadeOut;
    }
    if (opacity <= 0.005F)
        return;

    const double monScaledW = std::max(targetBox.x + targetBox.w, monitor->m_size.x * scale);
    const double padY = std::min(targetBox.h * 0.25, 22.0 * scale);
    const double localCursorY = std::clamp(
        (snapPreview.renderedCursorY - monitor->m_position.y) * scale,
        targetBox.y + padY,
        targetBox.y + targetBox.h - padY);

    // Windows 11-style expansion from the cursor's edge anchor into the destination half.
    const double seedW = std::min(targetBox.w, 84.0 * scale);
    const double seedH = std::min(targetBox.h, 150.0 * scale);
    const double seedX = snapPreview.edgeSide == 0 ? targetBox.x : (targetBox.x + targetBox.w - seedW);
    const double seedY = std::clamp(localCursorY - seedH * 0.5, targetBox.y, targetBox.y + targetBox.h - seedH);

    const CBox scaledBox = CBox{
        seedX + (targetBox.x - seedX) * expand,
        seedY + (targetBox.y - seedY) * expand,
        seedW + (targetBox.w - seedW) * expand,
        seedH + (targetBox.h - seedH) * expand,
    }.round();
    if (scaledBox.w <= 0 || scaledBox.h <= 0)
        return;

    const int scaledRound = std::max(0, static_cast<int>(std::lround(snapPreview.rounding * scale)));
    const int destBorder = std::max(1, static_cast<int>(std::lround(1.5 * scale)));
    auto &ctx = event.context->get();

    // Faint destination half highlight.
    CRectPassElement::SRectData fill;
    fill.box = scaledBox;
    fill.color = CHyprColor(snapPreview.r, snapPreview.g, snapPreview.b, 0.06F * opacity);
    fill.round = scaledRound;
    Render::IHyprRenderer::addPassElement(ctx, makeUnique<CRectPassElement>(fill));

    CBorderPassElement::SBorderData border;
    border.box = scaledBox;
    border.grad1 = Config::CGradientValueData(CHyprColor(snapPreview.r, snapPreview.g, snapPreview.b, 0.30F * opacity));
    border.round = scaledRound;
    border.borderSize = destBorder;
    Render::IHyprRenderer::addPassElement(ctx, makeUnique<CBorderPassElement>(border));

    // Calm pulsing ripples radiating from the display edge where the cursor is.
    constexpr double period = 1.6;
    const double breath = snapPreview.animate
        ? 0.5 + 0.5 * std::sin(elapsed * (2.0 * 3.14159265358979323846 / period))
        : 0.65;

    if (snapPreview.animate && !snapPreview.fadingOut) {
        const int waveBorder = std::max(1, static_cast<int>(std::lround(1.5 * scale)));
        const double maxWaveW = std::min(scaledBox.w, 128.0 * scale);
        const double maxWaveH = std::min(scaledBox.h, 250.0 * scale);
        for (int i = 0; i < 2; ++i) {
            const double p = std::fmod(elapsed / period + i * 0.5, 1.0);
            const double eased = 1.0 - std::pow(1.0 - p, 3.0);
            const float fade = static_cast<float>(std::pow(1.0 - p, 2.0)) * opacity;
            if (fade <= 0.005F)
                continue;

            const double waveW = std::clamp(10.0 * scale + (maxWaveW - 10.0 * scale) * eased, 4.0 * scale, scaledBox.w);
            const double waveH = std::clamp(48.0 * scale + (maxWaveH - 48.0 * scale) * eased, 24.0 * scale, scaledBox.h);
            const double waveX = snapPreview.edgeSide == 0 ? scaledBox.x : (scaledBox.x + scaledBox.w - waveW);
            const double waveY = std::clamp(localCursorY - waveH * 0.5, scaledBox.y, scaledBox.y + scaledBox.h - waveH);
            const CBox waveBox = CBox{waveX, waveY, waveW, waveH}.round();
            if (waveBox.w <= 0 || waveBox.h <= 0)
                continue;

            const int waveRound = std::min(
                std::max(scaledRound, static_cast<int>(std::lround(12.0 * scale))),
                static_cast<int>(std::min(waveBox.w, waveBox.h) * 0.5));

            CRectPassElement::SRectData waveFill;
            waveFill.box = waveBox;
            waveFill.color = CHyprColor(snapPreview.r, snapPreview.g, snapPreview.b, 0.13F * fade);
            waveFill.round = waveRound;
            Render::IHyprRenderer::addPassElement(ctx, makeUnique<CRectPassElement>(waveFill));

            CBorderPassElement::SBorderData waveRim;
            waveRim.box = waveBox;
            waveRim.grad1 = Config::CGradientValueData(CHyprColor(snapPreview.r, snapPreview.g, snapPreview.b, 0.40F * fade));
            waveRim.round = waveRound;
            waveRim.borderSize = waveBorder;
            Render::IHyprRenderer::addPassElement(ctx, makeUnique<CBorderPassElement>(waveRim));
        }
    }

    // Glowing anchor pill inside the usable display edge (never overlaps side bars or escapes damage).
    const double pillW = std::max(3.0, std::round(4.0 * scale));
    const double pillH = std::min(targetBox.h, (48.0 + 18.0 * breath) * scale);
    const double edgeInset = std::round(2.0 * scale);
    const double pillX = snapPreview.edgeSide == 0
        ? std::max(edgeInset, targetBox.x - pillW - edgeInset)
        : std::min(std::max(0.0, monScaledW - pillW - edgeInset), targetBox.x + targetBox.w + edgeInset);
    const double pillY = std::clamp(localCursorY - pillH * 0.5, targetBox.y, targetBox.y + targetBox.h - pillH);
    const CBox pillBox = CBox{pillX, pillY, pillW, pillH}.round();
    if (pillBox.w > 0 && pillBox.h > 0) {
        CRectPassElement::SRectData pill;
        pill.box = pillBox;
        pill.color = CHyprColor(snapPreview.r, snapPreview.g, snapPreview.b, static_cast<float>(0.50 + 0.35 * breath) * opacity);
        pill.round = std::max(1, static_cast<int>(pillBox.w * 0.5));
        Render::IHyprRenderer::addPassElement(ctx, makeUnique<CRectPassElement>(pill));
    }
}

void onDragMotion() {
    if (!g_layoutManager || !g_layoutManager->dragController() || !g_pInputManager)
        return;
    const auto &controller = g_layoutManager->dragController();
    if (controller->mode() != MBIND_MOVE) {
        if (draggingMove) {
            draggingMove = false;
            dwellActive = false;
            draggedWindow.reset();
            clearPreviewInternal();
        }
        return;
    }
    const auto dragTarget = controller->target();
    const auto window = dragTarget ? dragTarget->window() : nullptr;
    if (!window || !window->mapped() || !window->isFloating()) {
        if (draggingMove) {
            draggingMove = false;
            dwellActive = false;
            draggedWindow.reset();
            clearPreviewInternal();
        }
        return;
    }
    draggedWindow = window;
    draggingMove = true;
    if (!dragMotionEvent)
        return;

    const Vector2D cursor = g_pInputManager->getMouseCoordsInternal();
    if (!monitorZones.empty()) {
        const MonitorZone *zone = findMonitorZoneAt(cursor);
        if (!zone) {
            dwellActive = false;
            clearPreviewInternal(false);
            return;
        }
        int side = -1;
        bool isShared = false;
        if (cursor.x <= zone->usableLeft + edgeCursorZone) {
            side = 0;
            isShared = zone->sharedLeft;
        } else if (cursor.x >= zone->usableRight - edgeCursorZone) {
            side = 1;
            isShared = zone->sharedRight;
        }
        if (side < 0) {
            dwellActive = false;
            clearPreviewInternal(false);
            return;
        }
        if (isShared) {
            const auto now = std::chrono::steady_clock::now();
            if (!dwellActive || dwellMonitor != zone->name || dwellSide != side) {
                dwellActive = true;
                dwellMonitor = zone->name;
                dwellSide = side;
                dwellStartedAt = now;
                clearPreviewInternal(false);
                return;
            }
            if (std::chrono::duration<double>(now - dwellStartedAt).count() < sharedEdgeDwellSeconds)
                return;
        } else {
            dwellActive = false;
        }
        if (snapPreview.active && !snapPreview.fadingOut
            && snapPreview.monitorName == zone->name && snapPreview.edgeSide == side) {
            if (std::abs(snapPreview.cursorY - cursor.y) >= 0.5) {
                snapPreview.cursorY = cursor.y;
                damagePreviewBox(snapPreview.globalBox, snapPreview.monitorBox, false);
            }
            return;
        }
    }

    (void)dragMotionEvent->emit({PHLWINDOWREF(window), cursor.x, cursor.y});
}

void onDragEnded() {
    const bool hadPreview = snapPreview.active && !snapPreview.fadingOut;
    clearPreviewInternal(true);
    dwellActive = false;
    if (!draggingMove)
        return;
    draggingMove = false;
    const auto window = draggedWindow.lock();
    draggedWindow.reset();
    if (!window || !window->mapped() || !window->isFloating() || !g_pInputManager || !dragEndEvent)
        return;
    const Vector2D cursor = g_pInputManager->getMouseCoordsInternal();
    (void)dragEndEvent->emit({PHLWINDOWREF(window), cursor.x, cursor.y, hadPreview});
}

void onWindowClosed(const PHLWINDOW &window) {
    if (window && window == draggedWindow.lock()) {
        draggingMove = false;
        dwellActive = false;
        draggedWindow.reset();
        clearPreviewInternal();
    }
}
}

// ---- Frame glass: a glassy browser keeps its page fully visible ----
//
// Hyprland fades a window as a whole. For Chromium browsers the page is
// drawn again, unfaded, over the faded window, so only the frame (tabs,
// toolbar) stays frosted. Where the page starts comes from the browser's own
// saved layout (vertical tabs on, collapsed, their width).
namespace frameglass {
struct Browser {
    std::string prefs;
    std::filesystem::file_time_type seen{};
    std::chrono::steady_clock::time_point checked{};
    double left = 0, top = 0;
    bool known = false;
};
std::unordered_map<std::string, Browser> browsers;
CFunctionHook *addHook = nullptr;
using AddFn = void (*)(Render::CRenderPass *, UP<IPassElement> &&);

std::string home() {
    const char *h = std::getenv("HOME");
    return h ? h : "";
}

Browser *browserFor(const std::string &appID) {
    static const std::unordered_map<std::string, std::string> roots{
        {"google-chrome", "/.config/google-chrome"},
        {"google-chrome-beta", "/.config/google-chrome-beta"},
        {"google-chrome-unstable", "/.config/google-chrome-unstable"},
        {"chromium", "/.config/chromium"},
        {"brave-browser", "/.config/BraveSoftware/Brave-Browser"},
        {"vivaldi-stable", "/.config/vivaldi"},
        {"helium", "/.config/net.imput.helium"},
    };
    const auto root = roots.find(appID);
    if (root == roots.end())
        return nullptr;
    auto [it, fresh] = browsers.try_emplace(appID);
    if (fresh)
        it->second.prefs = home() + root->second + "/Default/Preferences";
    return &it->second;
}

// Re-reads the saved layout when it changes; looked at every two seconds.
void refresh(Browser &b) {
    const auto now = std::chrono::steady_clock::now();
    if (b.known && now - b.checked < std::chrono::seconds(2))
        return;
    b.checked = now;
    std::error_code ec;
    const auto stamp = std::filesystem::last_write_time(b.prefs, ec);
    if (ec) {
        b.known = true;
        b.left = 0;
        b.top = 80;
        return;
    }
    if (b.known && stamp == b.seen)
        return;
    b.seen = stamp;
    std::ifstream in(b.prefs);
    std::stringstream buf;
    buf << in.rdbuf();
    const std::string text = buf.str();
    bool vertical = false, collapsed = false;
    double width = 158;
    std::smatch m;
    static const std::regex blockRx(R"rx("vertical_tabs"\s*:\s*\{([^{}]*)\})rx");
    if (std::regex_search(text, m, blockRx)) {
        const std::string block = m[1];
        std::smatch v;
        if (std::regex_search(block, v, std::regex(R"rx("enabled"\s*:\s*(true|false))rx")))
            vertical = v[1] == "true";
        if (std::regex_search(block, v, std::regex(R"rx("collapsed_state"\s*:\s*(true|false))rx")))
            collapsed = v[1] == "true";
        if (std::regex_search(block, v, std::regex(R"rx("uncollapsed_width"\s*:\s*([0-9.]+))rx")))
            width = std::stod(v[1]);
    }
    // Measured on Chrome: the toolbar is 46 px tall, tabs across the top add
    // the strip above it; a collapsed strip is icons only. Erring small keeps
    // a sliver of frame solid rather than a sliver of page faded.
    b.top = vertical ? 46 : 80;
    b.left = vertical ? (collapsed ? 44 : std::max(0.0, width - 1)) : 0;
    b.known = true;
}

void hookedAdd(Render::CRenderPass *pass, UP<IPassElement> &&elem) {
    const auto original = reinterpret_cast<AddFn>(addHook->m_original);
    UP<IPassElement> copy;
    if (elem && elem->type() == EK_SURFACE) {
        auto *surface = static_cast<CSurfacePassElement *>(elem.get());
        const auto &d = surface->m_data;
        const auto window = d.pWindow;
        const auto monitor = d.pMonitor.lock();
        if (window && monitor && d.mainSurface && !d.popup && d.alpha < 0.999F) {
            if (Browser *b = browserFor(window->metadata().appID())) {
                refresh(*b);
                const CBox box = surface->getTexBox();
                const double scale = monitor->m_scale;
                const CBox screen{0, 0, monitor->m_pixelSize.x, monitor->m_pixelSize.y};
                const bool fullscreen = box.x <= 0.5 && box.y <= 0.5
                    && box.width >= screen.width - 0.5 && box.height >= screen.height - 0.5;
                CBox page = box;
                if (!fullscreen) {
                    page.x += b->left * scale;
                    page.width -= b->left * scale;
                    page.y += b->top * scale;
                    page.height -= b->top * scale;
                }
                if (page.width > 1 && page.height > 1) {
                    auto data = d;
                    data.alpha = 1.F;
                    data.blur = false;
                    data.clipBox = d.clipBox.width > 0 && d.clipBox.height > 0 ? d.clipBox.intersection(page) : page;
                    if (data.clipBox.width > 0 && data.clipBox.height > 0)
                        copy = makeUnique<CSurfacePassElement>(data);
                }
            }
        }
    }
    original(pass, std::move(elem));
    if (copy)
        original(pass, std::move(copy));
}

bool install(HANDLE handle) {
    // Looked up by its mangled name: that is what the search matches.
    for (const auto &match : HyprlandAPI::findFunctionsByName(handle, "_ZN6Render11CRenderPass3addE")) {
        if (match.demangled.find("Render::CRenderPass::add(") == std::string::npos)
            continue;
        addHook = HyprlandAPI::createFunctionHook(handle, match.address, reinterpret_cast<void *>(&hookedAdd));
        if (addHook && addHook->hook())
            return true;
        if (addHook)
            HyprlandAPI::removeFunctionHook(handle, addHook);
        addHook = nullptr;
    }
    return false;
}
}

APICALL EXPORT std::string PLUGIN_API_VERSION() {
    return HYPRLAND_API_VERSION;
}

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    if (std::string_view(__hyprland_api_get_hash()) != __hyprland_api_get_client_hash())
        throw std::runtime_error("Omagami anchor was compiled for a different Hyprland build");
    pluginHandle = handle;

    if (!HyprlandAPI::addLuaFunction(handle, "omagami", "attach_snap_anchor", attach))
        throw std::runtime_error("Could not register the Omagami snap anchor");
    if (!HyprlandAPI::addLuaFunction(handle, "omagami", "set_snap_preview", setSnapPreview))
        throw std::runtime_error("Could not register the Omagami snap preview");
    if (!HyprlandAPI::addLuaFunction(handle, "omagami", "clear_snap_preview", clearSnapPreview))
        throw std::runtime_error("Could not register the Omagami snap preview clear");
    if (!HyprlandAPI::addLuaFunction(handle, "omagami", "set_window_geom", setWindowGeom))
        throw std::runtime_error("Could not register the Omagami window geometry animator");
    if (!HyprlandAPI::addLuaFunction(handle, "omagami", "window_extents", windowExtents))
        throw std::runtime_error("Could not register the Omagami window extents");
    if (!HyprlandAPI::addLuaFunction(handle, "omagami", "set_monitor_zones", setMonitorZones))
        throw std::runtime_error("Could not register the Omagami monitor zones");
    if (!HyprlandAPI::addLuaFunction(handle, "omagami", "sync_drag_events", syncDragEvents))
        throw std::runtime_error("Could not register the Omagami drag event sync");

    const std::vector<CustomEvent::eType> dragMotionArgs{
        CustomEvent::TYPE_WINDOW, CustomEvent::TYPE_DOUBLE, CustomEvent::TYPE_DOUBLE};
    const std::vector<CustomEvent::eType> dragEndArgs{
        CustomEvent::TYPE_WINDOW, CustomEvent::TYPE_DOUBLE, CustomEvent::TYPE_DOUBLE, CustomEvent::TYPE_BOOL};
    dragMotionEvent = makeShared<CustomEvent>(std::string(dragMotionEventName), dragMotionArgs);
    dragEndEvent = makeShared<CustomEvent>(std::string(dragEndEventName), dragEndArgs);
    if (!HyprlandAPI::addEvent(handle, dragMotionEvent)) {
        dragMotionEvent.reset();
        dragEndEvent.reset();
        pluginHandle = nullptr;
        throw std::runtime_error("Could not register the Omagami drag motion event");
    }
    if (!HyprlandAPI::addEvent(handle, dragEndEvent)) {
        HyprlandAPI::removeEvent(handle, std::string(dragMotionEventName));
        dragMotionEvent.reset();
        dragEndEvent.reset();
        pluginHandle = nullptr;
        throw std::runtime_error("Could not register the Omagami drag end event");
    }

    // Not essential: without it a glassy browser just fades as a whole.
    (void)frameglass::install(handle);

    beforeRender = Event::bus()->m_events.render.pre.listen(alignDropdown);
    renderStage = Event::bus()->m_events.render.stage.listen(renderSnapPreview);
    windowClosed = Event::bus()->m_events.window.close.listen(onWindowClosed);
    if (g_layoutManager && g_layoutManager->dragController()) {
        dragMotion = g_layoutManager->dragController()->m_events.motion.listen(onDragMotion);
        dragEnded = g_layoutManager->dragController()->m_events.ended.listen(onDragEnded);
    }

    return {"omagami-hyprland", "Align the Omagami dropdown and handle drag edge-tiling", "Omagami", "1.1"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    if (frameglass::addHook && pluginHandle)
        HyprlandAPI::removeFunctionHook(pluginHandle, frameglass::addHook);
    frameglass::addHook = nullptr;
    dragMotion.reset();
    dragEnded.reset();
    windowClosed.reset();
    renderStage.reset();
    beforeRender.reset();
    clearPreviewInternal();
    monitorZones.clear();
    dwellActive = false;
    draggedWindow.reset();
    draggingMove = false;
    target.reset();
    dropdownSeenMapped = false;
    if (pluginHandle) {
        HyprlandAPI::removeEvent(pluginHandle, std::string(dragMotionEventName));
        HyprlandAPI::removeEvent(pluginHandle, std::string(dragEndEventName));
        pluginHandle = nullptr;
    }
    dragMotionEvent.reset();
    dragEndEvent.reset();
}
