-- Tests for lib/coords.lua (the real module, no mocks).
package.path = package.path .. ";pencil.koplugin/?.lua"

local Coords = require("lib/coords")

describe("Coords", function()
    -- Single visible page, centered with offsets, zoomed.
    local function singleSnap(zoom, off_x, off_y, va_x, va_y, va_h)
        return {
            gap = 0,
            states = {
                {
                    page = 5,
                    zoom = zoom or 1,
                    off_x = off_x or 0,
                    off_y = off_y or 0,
                    va_x = va_x or 0,
                    va_y = va_y or 0,
                    va_h = va_h or 1000,
                },
            },
        }
    end

    -- Two pages visible in scroll mode, separated by a gap.
    local function scrollSnap()
        return {
            gap = 8,
            states = {
                { page = 1, zoom = 1, off_x = 0, off_y = 0, va_x = 0, va_y = 0, va_h = 600 },
                { page = 2, zoom = 1, off_x = 0, off_y = 0, va_x = 0, va_y = 0, va_h = 600 },
            },
        }
    end

    describe("screenToPage", function()
        it("maps identity when zoom=1 and no offsets", function()
            local page, x, y, zoom = Coords.screenToPage(singleSnap(1), 100, 200)
            assert.equals(5, page)
            assert.equals(100, x)
            assert.equals(200, y)
            assert.equals(1, zoom)
        end)

        it("divides out zoom", function()
            local page, x, y = Coords.screenToPage(singleSnap(2), 100, 200)
            assert.equals(5, page)
            assert.equals(50, x)
            assert.equals(100, y)
        end)

        it("accounts for view offset and visible area origin", function()
            -- page centered: offset (10, 20); panned: visible_area origin (30, 40)
            local snap = singleSnap(2, 10, 20, 30, 40)
            local _, x, y = Coords.screenToPage(snap, 110, 220)
            -- x_p = (va_x + x_s - off_x) / zoom = (30 + 110 - 10) / 2
            assert.equals(65, x)
            -- y_p = (va_y + y_s - off_y) / zoom = (40 + 220 - 20) / 2
            assert.equals(120, y)
        end)

        it("resolves the second page in scroll mode", function()
            local page, _, y = Coords.screenToPage(scrollSnap(), 50, 700)
            assert.equals(2, page)
            -- 700 - 600 (first page) - 8 (gap) = 92
            assert.equals(92, y)
        end)

        it("returns nil for a point below all pages", function()
            local page = Coords.screenToPage(scrollSnap(), 50, 5000)
            assert.is_nil(page)
        end)
    end)

    describe("pageTransform", function()
        it("returns identity transform for zoom=1, no offsets", function()
            local off_x, off_y, zoom = Coords.pageTransform(singleSnap(1), 5)
            assert.equals(0, off_x)
            assert.equals(0, off_y)
            assert.equals(1, zoom)
        end)

        it("accumulates prior page heights and gaps in scroll mode", function()
            local off_x, off_y = Coords.pageTransform(scrollSnap(), 2)
            assert.equals(0, off_x)
            assert.equals(608, off_y)
        end)

        it("returns nil for a page not in the snapshot", function()
            assert.is_nil(Coords.pageTransform(scrollSnap(), 99))
        end)
    end)

    describe("round trip", function()
        local function roundTrip(snap, x_s, y_s)
            local page, x_p, y_p = Coords.screenToPage(snap, x_s, y_s)
            assert.is_not_nil(page)
            local off_x, off_y, zoom = Coords.pageTransform(snap, page)
            assert.is_not_nil(off_x)
            return off_x + x_p * zoom, off_y + y_p * zoom
        end

        it("is the identity in single-page mode with offsets and zoom", function()
            local snap = singleSnap(2.5, 12, 34, 56, 78)
            local x, y = roundTrip(snap, 321, 654)
            assert.is_true(math.abs(x - 321) < 1e-9)
            assert.is_true(math.abs(y - 654) < 1e-9)
        end)

        it("is the identity across the scroll-mode page boundary", function()
            local snap = scrollSnap()
            local x, y = roundTrip(snap, 50, 700)
            assert.equals(50, x)
            assert.equals(700, y)
        end)
    end)
end)
