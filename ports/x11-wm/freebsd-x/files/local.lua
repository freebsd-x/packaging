-- packaging/recovery/local.lua — /boot/lua/local.lua of a system the installer made.
--
-- "Recovery" in the boot menu, when the disk has a recovery partition; and Recovery by
-- itself when the system didn't come up twice in a row. How often it was started is kept in
-- the pool (the loader's nvstore) as freebsdx_starts; the running system puts it back to 0
-- once the sign-in screen or a desktop is up (rc.d/freebsdx_started). Settings' Open Recovery
-- puts "recovery" there instead.
--
-- Whatever goes wrong here, the usual menu comes: nothing may keep a computer from starting.

local color = require("color")
local config = require("config")
local core = require("core")

local MARK = "/etc/freebsdx-recovery"
local ROOT = "ufs:/dev/gpt/fbx-recovery"
local COUNT = "freebsdx_starts"

local recovery

-- The partition with the mark, "disk0p3:". Looked for only on the disks' first partitions.
local function find()
	if recovery == nil then
		recovery = false
		for disk = 0, 7 do
			for part = 1, 6 do
				local dev = "disk" .. disk .. "p" .. part .. ":"
				local f = io.open(dev .. MARK)
				if f ~= nil then
					io.close(f)
					recovery = dev
					return recovery
				end
			end
		end
	end
	return recovery
end

local function count(n)
	-- (Through the store, which has the pool's name: a plain setenv is forgotten the
	-- first time.)
	local pool = (loader.getenv("currdev") or ""):match("^zfs:([^/:]+)")
	if pool ~= nil then
		loader.perform("nvstore " .. pool .. " " .. COUNT .. " " .. n)
	end
end

local function start()
	if loader.getenv("kernelname") ~= nil then
		loader.perform("unload")
	end
	count(0)
	-- Its own kernel, modules and settings, not the broken system's.
	loader.setenv("currdev", find())
	loader.setenv("loaddev", find())
	config.reload()
	loader.setenv("vfs.root.mountfrom", ROOT)
	core.boot()
end

local function setup()
	local menu = require("menu")
	menu.welcome.all_entries.vendor = {
		entry_type = core.MENU_ENTRY,
		name = "Reco" .. color.highlight("V") .. "ery",
		func = start,
		visible = function()
			return find() ~= false
		end,
		alias = {"v", "V"},
	}
	if not core.isZFSBoot() then
		return
	end
	-- Asked for in Settings ("recovery" in place of a number): once, and with no wait.
	if loader.getenv(COUNT) == "recovery" and find() then
		start()
		return
	end
	local starts = tonumber(loader.getenv(COUNT) or "0") or 0
	if starts < 2 or not find() then
		count(starts + 1)
		return
	end
	printc("\nFreeBSD-X didn't start the last two times.\n" ..
	    "Recovery starts in 10 seconds. Press a key for the boot menu instead.\n")
	local till = loader.time() + 10
	while loader.time() < till do
		if io.ischar() then
			io.getchar()
			count(1)
			return
		end
		loader.delay(50000)
	end
	start()
end

local ok, why = pcall(setup)
if not ok then
	print("Recovery: " .. tostring(why))
end
