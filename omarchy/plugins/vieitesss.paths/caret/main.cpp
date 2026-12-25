// Adds `hyprctl caret`: where the focused app's text cursor is, as "x y w h"
// in global layout coordinates, or "none" when the app does not report one.
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/desktop/view/WLSurface.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>

#include <cmath>
#include <format>
#include <stdexcept>

static SP<IPC::Socket1::SCommand> command;

static std::string caret() {
    if (!g_pInputManager)
        return "none";

    auto* const INPUT = g_pInputManager->m_relay.getFocusedTextInput();
    if (!INPUT || !INPUT->isEnabled() || !INPUT->hasCursorRectangle())
        return "none";

    const auto RESOURCE = INPUT->focusedSurface();
    if (!RESOURCE)
        return "none";

    const auto SURFACE = Desktop::View::CWLSurface::fromResource(RESOURCE);
    if (!SURFACE)
        return "none";

    const auto BOX = SURFACE->getSurfaceBoxGlobal();
    if (!BOX)
        return "none";

    // The rectangle is relative to the surface.
    const CBox RECT = INPUT->cursorBox();
    return std::format("{} {} {} {}", std::lround(BOX->x + RECT.x), std::lround(BOX->y + RECT.y), std::lround(RECT.w), std::lround(RECT.h));
}

APICALL EXPORT std::string PLUGIN_API_VERSION() {
    return HYPRLAND_API_VERSION;
}

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    // Built for another Hyprland: refuse to load rather than read its memory wrong.
    if (std::string{__hyprland_api_get_hash()} != __hyprland_api_get_client_hash())
        throw std::runtime_error("caret: built for another Hyprland version");

    command = HyprlandAPI::registerHyprCtlCommand(handle, {.name = "caret", .handler = [](const IPC::Socket1::SRequest&) -> IPC::Socket1::SResponse { return caret(); }});
    return {"caret", "Reports the focused app's text cursor position", "vieitesss", "1.0"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    command.reset();
}
