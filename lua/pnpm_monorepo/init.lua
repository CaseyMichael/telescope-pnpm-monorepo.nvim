local utils = require("pnpm_monorepo.utils")

---@class pnpm_monorepo.UserConfig
---@field silent? boolean Suppress notification messages
---@field autoload_telescope? boolean Automatically load Telescope extension
---@field telescope_opts? table Telescope picker options (see :h telescope.defaults)
---@field module_dir? string Subpath that marks a module-bearing package (e.g. "src/modules")

---@class pnpm_monorepo.InternalConfig
---@field silent boolean
---@field autoload_telescope boolean
---@field telescope_opts table Telescope picker options
---@field module_dir string Subpath that marks a module-bearing package

local M = {}

---Sentinel value for the "back to packages" entry shown in module mode.
---@type string
M.PACKAGES_SENTINEL = "\0pnpm_monorepo:packages"

---@type table<string, string[]>
M.monorepoVars = {}

---@type string
M.currentMonorepo = vim.fn.getcwd()

---@type string[]
M.currentProjects = {}

---@type pnpm_monorepo.InternalConfig
local default_config = {
	silent = false,
	autoload_telescope = true,
	telescope_opts = {
		layout_config = {
			width = 0.60,
			height = 0.60,
			prompt_position = "top",
		},
	},
	module_dir = "src/modules",
}

---@type pnpm_monorepo.InternalConfig
M.config = vim.deepcopy(default_config)

---Deep merge user config into default config
---@param default pnpm_monorepo.InternalConfig
---@param user pnpm_monorepo.UserConfig
---@return pnpm_monorepo.InternalConfig
local function merge_config(default, user)
	local merged = vim.deepcopy(default)
	if not user then
		return merged
	end

	for k, v in pairs(user) do
		if merged[k] ~= nil then
			-- Deep merge telescope_opts if provided
			if k == "telescope_opts" and type(v) == "table" and type(merged[k]) == "table" then
				merged[k] = vim.tbl_deep_extend("force", merged[k], v)
			else
				merged[k] = v
			end
		end
	end

	return merged
end

---Validate configuration with path-prefixed error messages
---@param path string The path to the field being validated
---@param tbl table The table to validate
---@see vim.validate
---@return boolean is_valid
---@return string|nil error_message
local function validate_path(path, tbl)
	local ok, err = pcall(vim.validate, tbl)
	return ok, err and (path .. "." .. err) or nil
end

---Validate user configuration
---@param cfg pnpm_monorepo.InternalConfig
---@return boolean is_valid
---@return string|nil error_message
local function validate_config(cfg)
	local ok, err = validate_path("pnpm_monorepo.config", {
		silent = { cfg.silent, "boolean" },
		autoload_telescope = { cfg.autoload_telescope, "boolean" },
		telescope_opts = { cfg.telescope_opts, "table" },
		module_dir = { cfg.module_dir, "string" },
	})
	return ok, err
end

---Load Telescope extension if available and enabled
local function load_telescope_extension()
	if not M.config.autoload_telescope then
		return
	end

	local has_telescope, telescope = pcall(require, "telescope")
	if has_telescope then
		-- Use pcall to handle cases where extension might already be loaded
		pcall(telescope.load_extension, "pnpm_monorepo")
	end
end

---Setup the plugin with user configuration
---@param user_config? pnpm_monorepo.UserConfig
function M.setup(user_config)
	-- Merge user config with defaults
	local merged_config = merge_config(default_config, user_config)

	-- Validate merged config
	local is_valid, err_msg = validate_config(merged_config)
	if not is_valid then
		vim.notify(
			"pnpm_monorepo: Invalid configuration: " .. (err_msg or "unknown error"),
			vim.log.levels.ERROR
		)
		-- Use default config on validation failure
		merged_config = vim.deepcopy(default_config)
	end

	M.config = merged_config

	vim.opt.autochdir = false

	-- Auto-detect monorepo root from pnpm-workspace.yaml
	M.currentMonorepo = M.detect_monorepo_root()

	-- Auto-detect projects from pnpm-workspace.yaml
	M.load_pnpm_projects()

	-- Load telescope extension if enabled
	load_telescope_extension()

	-- Setup session load autocmd
	vim.api.nvim_create_autocmd("SessionLoadPost", {
		callback = function()
			M.change_monorepo(vim.fn.getcwd())
		end,
	})
end

---Load projects list by auto-detecting from pnpm-workspace.yaml
function M.load_pnpm_projects()
	-- Ensure currentMonorepo is set
	if not M.currentMonorepo or M.currentMonorepo == "" then
		M.currentMonorepo = M.detect_monorepo_root()
	end

	local detected_projects = utils.auto_detect_projects(M.currentMonorepo)
	local projects = {}

	-- Always include root directory as the first option
	table.insert(projects, "/")

	-- Add detected projects if any
	if detected_projects and #detected_projects > 0 then
		for _, project in ipairs(detected_projects) do
			-- Skip root if it was already detected (shouldn't happen, but be safe)
			if project ~= "/" then
				table.insert(projects, project)
			end
		end
	end

	-- Ensure we always have at least the root project
	if #projects == 0 then
		table.insert(projects, "/")
	end

	M.monorepoVars[M.currentMonorepo] = projects
	M.currentProjects = M.monorepoVars[M.currentMonorepo] or projects
end

---@class pnpm_monorepo.PickerEntry
---@field value string Path relative to the monorepo root, or PACKAGES_SENTINEL
---@field display string Text shown in the picker

---@class pnpm_monorepo.PickerContext
---@field mode "package"|"module"
---@field entries string[]|pnpm_monorepo.PickerEntry[]

---Decide what the picker should show based on the current directory.
---In a package that contains `module_dir` (e.g. apps/weaver/src/modules), lists
---that package's modules; otherwise falls back to the pnpm package list.
---@return pnpm_monorepo.PickerContext
function M.resolve_picker_context()
	-- Resolve both to realpaths so a symlinked repo root (e.g. /var -> /private/var)
	-- doesn't break the boundary check or the relative-path math below.
	local uv = vim.uv or vim.loop
	local cwd = uv.fs_realpath(vim.fn.getcwd()) or vim.fn.getcwd()
	local monorepo_root = uv.fs_realpath(M.currentMonorepo) or M.currentMonorepo

	local package_root = utils.find_enclosing_package(cwd, monorepo_root)

	if package_root then
		local modules = utils.list_modules(package_root, M.config.module_dir)
		if #modules > 0 then
			local Path = require("plenary.path")
			local modules_root = Path:new(package_root):joinpath(M.config.module_dir)
			local entries = { { value = M.PACKAGES_SENTINEL, display = "⬆ packages" } }
			for _, name in ipairs(modules) do
				local rel = modules_root:joinpath(name):make_relative(monorepo_root)
				table.insert(entries, { value = utils.format_path(rel), display = name })
			end
			return { mode = "module", entries = entries }
		end
	end

	return { mode = "package", entries = M.currentProjects }
end

---Change to a different monorepo
---@param path string Path to the new monorepo
function M.change_monorepo(path)
	-- Auto-detect monorepo root from the provided path
	M.currentMonorepo = M.detect_monorepo_root(path)
	-- Load projects for the new monorepo
	M.load_pnpm_projects()
end

---Detect monorepo root from pnpm-workspace.yaml location
---@param start_path? string Starting path for detection
---@return string
function M.detect_monorepo_root(start_path)
	start_path = start_path or vim.fn.getcwd()
	local workspace_file = utils.find_pnpm_workspace(start_path)
	if workspace_file then
		local Path = require("plenary.path")
		return Path:new(workspace_file):parent().filename
	end
	return start_path
end

return M
