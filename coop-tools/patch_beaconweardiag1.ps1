# patch_beaconweardiag1.ps1 -- TEMPORARY DIAGNOSTICS (COOP-DIAG TEMP): lines in coop_lua.log about the wear of the equipment during a beacon journey and about the game clock.
# Questions: (1) why does a client's outfit and helmet not wear (weapons do)? Lines "DIAG wear": every weapon/outfit/helmet item with its condition before the wear, right after it, and 3 s later.
# (2) does the game clock of a client run? Lines "DIAG clock": game seconds and time_global right after the journey and 10 s later.
# File: ixr_addons\zzzzzzzzzzzzzzzzzzzzzzzzzzz_pf-vehicle-gps\scripts\lz_nm_beacons.script (the active copy, in the fork). ASCII only. Backup .bak_beaconweardiag1.
# Removed by patch_beaconweardiag_remove.ps1 BEFORE the commit and before the pack for friends.
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$lua = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray\ixr_addons\zzzzzzzzzzzzzzzzzzzzzzzzzzz_pf-vehicle-gps\scripts\lz_nm_beacons.script'
try {
    if (-not (Test-Path $lua)) { throw "missing file: $lua" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($lua))
    $nl = "`n"; if ($s.Contains("`r`n")) { $nl = "`r`n" }
    if ($s.Contains('COOP-DIAG TEMP begin')) { throw "diagnostics already in the file" }
    if (-not $s.Contains('impl.coop_step4_client_update = coop_client_update')) { throw "edit 24 is not applied (run apply_coop_patch.ps1 first)" }
    $block = @(
        '-- COOP-DIAG TEMP begin',
        'function impl.coop_diag_items()',
        '	local list = {}',
        '	pcall(function()',
        '		db.actor:iterate_inventory(function(_, item)',
        '			local w = core.is_weapon(item)',
        '			local o = core.is_outfit_or_helmet(item)',
        '			if w or o then table.insert(list, { id = item:id(), sec = item:section(), w = w, o = o, c = item:condition() }) end',
        '		end, db.actor)',
        '	end)',
        '	return list',
        'end',
        'function impl.coop_diag_log_items(tag, list)',
        '	for _, it in ipairs(list) do',
        '		impl.coop_beacon_log(string.format("[coop-beacons] DIAG wear %s host=%s id=%s sec=%s weapon=%s outfit_or_helmet=%s cond=%.4f", tag, tostring(alife() ~= nil), tostring(it.id), tostring(it.sec), tostring(it.w), tostring(it.o), tonumber(it.c) or -1))',
        '	end',
        'end',
        'function impl.coop_diag_clock(tag)',
        '	local seconds = -1',
        '	pcall(function() seconds = game.get_game_time():diffSec(level.get_start_time()) end)',
        '	impl.coop_beacon_log(string.format("[coop-beacons] DIAG clock %s host=%s game_s=%.1f time_global=%d", tag, tostring(alife() ~= nil), seconds, time_global()))',
        'end',
        'impl.coop_diag_damage = impl.damage_travel_equipment',
        'function impl.damage_travel_equipment(estimated_damage)',
        '	local before = impl.coop_diag_items()',
        '	impl.coop_diag_log_items("before", before)',
        '	local result = impl.coop_diag_damage(estimated_damage)',
        '	impl.coop_diag_log_items("after", impl.coop_diag_items())',
        '	impl.coop_diag_clock("journey")',
        '	impl.coop_diag_later = { due = time_global() + 3000, clock_due = time_global() + 10000 }',
        '	return result',
        'end',
        'impl.coop_diag_step_update = coop_client_update',
        'function coop_client_update()',
        '	impl.coop_diag_step_update()',
        '	local later = impl.coop_diag_later',
        '	if later and alife() == nil and db.actor then',
        '		local now = time_global()',
        '		if later.due and now >= later.due then later.due = nil; impl.coop_diag_log_items("later", impl.coop_diag_items()) end',
        '		if later.clock_due and now >= later.clock_due then later.clock_due = nil; impl.coop_diag_clock("plus10s") end',
        '	end',
        'end',
        '-- COOP-DIAG TEMP end'
    ) -join $nl
    if (-not $s.EndsWith($nl)) { $s = $s + $nl }
    $s = $s + $nl + $block + $nl
    Copy-Item $lua ($lua + '.bak_beaconweardiag1') -Force
    [System.IO.File]::WriteAllBytes($lua, $enc.GetBytes($s))
    Write-Host "OK: diagnostics added (backup bak_beaconweardiag1)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
