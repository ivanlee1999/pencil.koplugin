-- Tests for the pen-bridge stroke ingestion path (ingestBatch and friends).
--
-- Follows this repo's convention of copying the logic under test into a
-- mock (main.lua can't be loaded outside KOReader), except the coordinate
-- math, which is the real lib/coords module.
package.path = package.path .. ";pencil.koplugin/?.lua"

local Coords = require("lib/coords")

local TOOL_PEN = "pen"
local TOOL_ERASER = "eraser"

local function makePencil(snap)
    local pencil = {
        strokes = {},
        page_strokes = {},
        undo_stack = {},
        deferred_work_scheduled = 0,
        current_tool = TOOL_PEN,
        pen_snapshot = snap,
        tool_settings = {
            [TOOL_PEN] = { width = 4, color_name = "Black", alpha = 255 },
            [TOOL_ERASER] = { width = 20 },
        },
    }

    -- copies of the main.lua logic under test --

    function pencil:mapPenPoint(s, x_s, y_s)
        if s.mode == "rolling" then
            return s.page, x_s, y_s, nil
        end
        return Coords.screenToPage(s, x_s, y_s)
    end

    function pencil:startRawStroke(page)
        local ts = self.tool_settings[self.current_tool] or self.tool_settings[TOOL_PEN]
        self.current_stroke = {
            page = page,
            tool = self.current_tool,
            points = {},
            width = ts.width,
            color_name = ts.color_name,
            alpha = ts.alpha,
            datetime = 0,
        }
    end

    function pencil:endRawStroke()
        if self.current_stroke and #self.current_stroke.points >= 1 then
            table.insert(self.strokes, self.current_stroke)
            local page = self.current_stroke.page
            self.page_strokes[page] = self.page_strokes[page] or {}
            table.insert(self.page_strokes[page], #self.strokes)
            table.insert(self.undo_stack, {
                type = "add",
                stroke_idx = #self.strokes,
                stroke = self.current_stroke,
            })
        end
        self.current_stroke = nil
    end

    function pencil:scheduleDeferredWork()
        self.deferred_work_scheduled = self.deferred_work_scheduled + 1
    end

    function pencil:isPointNearStroke(x, y, stroke, threshold)
        for _, p in ipairs(stroke.points) do
            local dx, dy = p.x - x, p.y - y
            if dx * dx + dy * dy <= threshold * threshold then
                return true
            end
        end
        return false
    end

    function pencil:rebuildPageIndex()
        self.page_strokes = {}
        for i, stroke in ipairs(self.strokes) do
            local page = stroke.page
            self.page_strokes[page] = self.page_strokes[page] or {}
            table.insert(self.page_strokes[page], i)
        end
    end

    function pencil:rebuildAnnotationGroups() end

    function pencil:applyEraserPath(page, pts, space, zoom)
        local threshold = self.tool_settings[TOOL_ERASER].width
        if space == "page" and zoom then
            threshold = threshold / zoom
        end
        local page_indices = self.page_strokes and self.page_strokes[page] or nil
        if not page_indices then return end
        local hit_list = {}
        for _, i in ipairs(page_indices) do
            local stroke = self.strokes[i]
            if stroke and stroke.coord_space == space then
                for _, pt in ipairs(pts) do
                    if self:isPointNearStroke(pt.x, pt.y, stroke, threshold) then
                        table.insert(hit_list, i)
                        break
                    end
                end
            end
        end
        if #hit_list == 0 then return end
        local all_deleted = {}
        table.sort(hit_list, function(a, b) return a > b end)
        for _, idx in ipairs(hit_list) do
            table.insert(all_deleted, self.strokes[idx])
            table.remove(self.strokes, idx)
        end
        self:rebuildPageIndex()
        self:rebuildAnnotationGroups()
        table.insert(self.undo_stack, { type = "delete", strokes = all_deleted })
        self:scheduleDeferredWork()
        self._erase_dirty = true
    end

    -- ingestBatch's core, minus the android/rapidjson plumbing: takes the
    -- already-decoded batch table.
    function pencil:ingestDecodedBatch(batch)
        local snap = self.pen_snapshot
        if not snap then return end
        for _, s in ipairs(batch) do
            local pts, page, zoom = {}, nil, nil
            for _, p in ipairs(s.points or {}) do
                local pg, x, y, z = self:mapPenPoint(snap, p[1], p[2])
                if pg then
                    page = page or pg
                    zoom = zoom or z
                    if pg == page then
                        table.insert(pts, { x = x, y = y, p = p[3] })
                    end
                end
            end
            if page and #pts > 0 then
                local space = snap.mode == "paging" and "page" or nil
                if s.eraser then
                    self:applyEraserPath(page, pts, space, zoom)
                else
                    self:startRawStroke(page)
                    self.current_stroke.points = pts
                    if space == "page" and zoom then
                        self.current_stroke.coord_space = "page"
                        self.current_stroke.width = self.current_stroke.width / zoom
                    end
                    self:endRawStroke()
                end
            end
        end
    end

    return pencil
end

local function pagingSnap()
    return {
        mode = "paging",
        gap = 0,
        states = {
            { page = 7, zoom = 2, off_x = 0, off_y = 0, va_x = 0, va_y = 0, va_h = 1000 },
        },
    }
end

local function scrollSnap()
    return {
        mode = "paging",
        gap = 8,
        states = {
            { page = 1, zoom = 1, off_x = 0, off_y = 0, va_x = 0, va_y = 0, va_h = 600 },
            { page = 2, zoom = 1, off_x = 0, off_y = 0, va_x = 0, va_y = 0, va_h = 600 },
        },
    }
end

describe("ingestBatch", function()
    it("stores a paging pen stroke in page space with zoom-scaled width", function()
        local pencil = makePencil(pagingSnap())
        pencil:ingestDecodedBatch({
            { eraser = false, points = { { 100, 200, 0.5 }, { 110, 210, 0.6 } } },
        })
        assert.equals(1, #pencil.strokes)
        local stroke = pencil.strokes[1]
        assert.equals(7, stroke.page)
        assert.equals("page", stroke.coord_space)
        assert.equals(2, stroke.width)          -- 4 / zoom 2
        assert.equals(50, stroke.points[1].x)   -- 100 / zoom 2
        assert.equals(100, stroke.points[1].y)
        assert.equals(0.5, stroke.points[1].p)  -- pressure carried through
        assert.equals("add", pencil.undo_stack[1].type)
        assert.equals(1, pencil.undo_stack[1].stroke_idx)
        assert.equals(stroke, pencil.undo_stack[1].stroke)  -- identity for stable undo
        assert.same({ 1 }, pencil.page_strokes[7])
    end)

    it("stores a rolling stroke in screen space with no coord_space", function()
        local pencil = makePencil({ mode = "rolling", page = 42 })
        pencil:ingestDecodedBatch({
            { eraser = false, points = { { 100, 200, 0.5 } } },
        })
        local stroke = pencil.strokes[1]
        assert.equals(42, stroke.page)
        assert.is_nil(stroke.coord_space)
        assert.equals(100, stroke.points[1].x)
        assert.equals(4, stroke.width)
    end)

    it("clips a stroke crossing a scroll-mode page boundary to its first page", function()
        local pencil = makePencil(scrollSnap())
        pencil:ingestDecodedBatch({
            -- second point falls on page 2 (y > 608)
            { eraser = false, points = { { 50, 590, 1 }, { 50, 700, 1 } } },
        })
        assert.equals(1, #pencil.strokes)
        assert.equals(1, pencil.strokes[1].page)
        assert.equals(1, #pencil.strokes[1].points)
    end)

    it("drops strokes with no mappable points", function()
        local pencil = makePencil(scrollSnap())
        pencil:ingestDecodedBatch({
            { eraser = false, points = { { 50, 5000, 1 } } },  -- below all pages
            { eraser = false, points = {} },
        })
        assert.equals(0, #pencil.strokes)
        assert.equals(0, #pencil.undo_stack)
    end)

    it("erases along an eraser path with one undo entry", function()
        local pencil = makePencil(pagingSnap())
        pencil:ingestDecodedBatch({
            { eraser = false, points = { { 100, 200, 1 } } },
            { eraser = false, points = { { 104, 204, 1 } } },
            { eraser = false, points = { { 400, 400, 1 } } },
        })
        assert.equals(3, #pencil.strokes)
        -- eraser pass over the first two strokes (page coords 50,100 / 52,102)
        pencil:ingestDecodedBatch({
            { eraser = true, points = { { 100, 200, 1 }, { 108, 208, 1 } } },
        })
        assert.equals(1, #pencil.strokes)
        assert.equals(200, pencil.strokes[1].points[1].x)  -- 400/2: survivor
        local last = pencil.undo_stack[#pencil.undo_stack]
        assert.equals("delete", last.type)
        assert.equals(2, #last.strokes)
        assert.is_true(pencil._erase_dirty)
    end)

    it("does not erase strokes stored in a different coordinate space", function()
        local pencil = makePencil(pagingSnap())
        -- legacy screen-space stroke on the same page (no coord_space)
        table.insert(pencil.strokes, {
            page = 7, tool = TOOL_PEN, width = 4,
            points = { { x = 50, y = 100 } },
        })
        pencil:rebuildPageIndex()  -- make sure the space filter, not a
                                   -- missing index, is what protects it
        pencil:ingestDecodedBatch({
            { eraser = true, points = { { 100, 200, 1 } } },  -- page coords 50,100
        })
        assert.equals(1, #pencil.strokes)  -- untouched
        assert.equals(0, #pencil.undo_stack)
    end)
end)
