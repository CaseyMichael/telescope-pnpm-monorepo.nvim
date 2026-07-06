local utils = require("pnpm_monorepo.utils")
local pnpm_monorepo = require("pnpm_monorepo")

-- Build a fixture monorepo tree under a temp dir:
--   <root>/                      (no package.json)
--   <root>/apps/weaver/package.json
--   <root>/apps/weaver/src/modules/{auth,billing,__tests__}/
--   <root>/packages/foo/package.json
local root

local function touch(path)
  local f = assert(io.open(path, "w"))
  f:write("{}")
  f:close()
end

describe("weaver modules", function()
  before_each(function()
    root = vim.fn.tempname()
    vim.fn.mkdir(root .. "/apps/weaver/src/modules/auth", "p")
    vim.fn.mkdir(root .. "/apps/weaver/src/modules/billing", "p")
    vim.fn.mkdir(root .. "/apps/weaver/src/modules/__tests__", "p")
    vim.fn.mkdir(root .. "/packages/foo", "p")
    touch(root .. "/apps/weaver/package.json")
    touch(root .. "/packages/foo/package.json")
  end)

  after_each(function()
    vim.fn.delete(root, "rf")
  end)

  describe("find_enclosing_package", function()
    local cases = {
      { name = "cwd inside weaver modules -> weaver root", from = "/apps/weaver/src/modules/billing", want = "/apps/weaver" },
      { name = "cwd at weaver root -> weaver root", from = "/apps/weaver", want = "/apps/weaver" },
      { name = "cwd in a plain package -> that package", from = "/packages/foo", want = "/packages/foo" },
      { name = "cwd at monorepo root (no package.json) -> nil", from = "", want = nil },
    }

    for _, c in ipairs(cases) do
      it(c.name, function()
        local got = utils.find_enclosing_package(root .. c.from, root)
        if c.want == nil then
          assert.is_nil(got)
        else
          assert.are.equal(root .. c.want, got)
        end
      end)
    end
  end)

  describe("list_modules", function()
    it("returns module dirs sorted, excluding excluded_dirs", function()
      local got = utils.list_modules(root .. "/apps/weaver", "src/modules")
      assert.are.same({ "auth", "billing" }, got)
    end)

    it("returns empty when the module dir does not exist", function()
      assert.are.same({}, utils.list_modules(root .. "/packages/foo", "src/modules"))
    end)
  end)

  describe("resolve_picker_context", function()
    local prev_cwd
    before_each(function()
      prev_cwd = vim.fn.getcwd()
      pnpm_monorepo.currentMonorepo = root
      pnpm_monorepo.currentProjects = { "/", "/apps/weaver", "/packages/foo" }
      pnpm_monorepo.config.module_dir = "src/modules"
    end)
    after_each(function()
      vim.cmd("cd " .. vim.fn.fnameescape(prev_cwd))
    end)

    it("module mode inside weaver: escape entry first, then modules", function()
      vim.cmd("cd " .. vim.fn.fnameescape(root .. "/apps/weaver"))
      local ctx = pnpm_monorepo.resolve_picker_context()
      assert.are.equal("module", ctx.mode)
      assert.are.equal(pnpm_monorepo.PACKAGES_SENTINEL, ctx.entries[1].value)
      assert.are.equal("⬆ packages", ctx.entries[1].display)
      assert.are.same(
        { { value = "/apps/weaver/src/modules/auth", display = "auth" },
          { value = "/apps/weaver/src/modules/billing", display = "billing" } },
        { ctx.entries[2], ctx.entries[3] }
      )
    end)

    it("package mode in a plain package", function()
      vim.cmd("cd " .. vim.fn.fnameescape(root .. "/packages/foo"))
      local ctx = pnpm_monorepo.resolve_picker_context()
      assert.are.equal("package", ctx.mode)
      assert.are.same(pnpm_monorepo.currentProjects, ctx.entries)
    end)
  end)
end)
