--[[--
Coordinate transforms between screen space and page space for paged
documents (PDF/DjVu/CBZ).

Pure functions over a "snapshot" of KOReader's ReaderView geometry, so they
are testable without a KOReader environment. A snapshot looks like:

    {
        gap = <page gap height in screen px, scroll mode>,
        states = {
            { page = n, zoom = z,
              off_x = state.offset.x,  off_y = state.offset.y,
              va_x = visible_area.x,   va_y = visible_area.y,
              va_h = visible_area.h },
            ...  -- one entry per visible page (single-page mode: exactly one)
        },
    }

The math mirrors ReaderView:getScrollPagePosition / getSinglePagePosition
(screen -> page) and getScrollPageRect / getSinglePageRect (page -> screen)
from frontend/apps/reader/modules/readerview.lua.

@module pencil.lib.coords
--]]--

local Coords = {}

--- Map a screen point to page coordinates.
-- Walks the visible page states top to bottom (scroll mode may show several
-- pages at once, separated by `gap`).
-- @param snap geometry snapshot (see module doc)
-- @param x_s screen x
-- @param y_s screen y
-- @return page, x_p, y_p, zoom — or nil when the point maps to no page
function Coords.screenToPage(snap, x_s, y_s)
    local y = y_s
    for _, st in ipairs(snap.states) do
        if y < st.va_h + st.off_y then
            return st.page,
                (st.va_x + x_s - st.off_x) / st.zoom,
                (st.va_y + y - st.off_y) / st.zoom,
                st.zoom
        end
        y = y - st.va_h - (snap.gap or 0)
    end
end

--- Page -> screen affine transform for one page of a snapshot.
-- screen = offset + page_coord * zoom
-- @param snap geometry snapshot
-- @param page page number to locate
-- @return off_x, off_y, zoom — or nil when the page is not in the snapshot
function Coords.pageTransform(snap, page)
    local y_acc = 0
    for _, st in ipairs(snap.states) do
        if st.page == page then
            return st.off_x - st.va_x,
                y_acc + st.off_y - st.va_y,
                st.zoom
        end
        y_acc = y_acc + st.va_h + (snap.gap or 0)
    end
end

return Coords
