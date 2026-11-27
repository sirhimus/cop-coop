# patch_alifeobject1.ps1 -- alife():object(id[, no_assert]) must find the items that PLAYERS carry (coop only).
# In the coop the items of a player are created by Process_spawn and are NOT in the A-Life object registry (game_sv_mp has no OnCreate), so Lua code like
# lz_orders (collect_eligible_items: alife():object(item:id(), true)) saw an empty inventory ("not enough items" with everything in the bag).
# Fix: when the registry has no such object, the script binding returns the SERVER ENTITY of an inventory item that someone carries (ID_Parent != 0xffff).
# Such an item is really online (the clients hold it), so m_bOnline is set: then alife():release() takes its GE_DESTROY branch (the registry branch would break on an unregistered object).
# Engine: xrGame/alife_simulator_script.cpp (CRLF). ASCII only. Nothing is written unless all anchors match exactly once. Backup .bak_alifeobject1
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$f = 'B:\dev\cop-engine\engine\src\xrGame\alife_simulator_script.cpp'
function RxOnce($s, $rx, $what) {
    $ms = [regex]::Matches($s, $rx)
    if ($ms.Count -ne 1) { throw ($what + ": matches=" + $ms.Count + " (need 1)") }
    return $ms[0]
}
try {
    if (-not (Test-Path $f)) { throw "missing file: $f" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($f))
    if ($s.Contains('coop_carried_item')) { throw "patch already applied?" }
    $eol = "`n"; $nlPos = $s.IndexOf("`n"); if ($nlPos -gt 0 -and $s[$nlPos - 1] -eq "`r") { $eol = "`r`n" }
    $m2 = RxOnce $s 'return\s+\(self_->objects\(\)\.object\(id,no_assert\)\);' 'alife_object (id, no_assert) return'
    $m1 = RxOnce $s 'return\s+\(self_->objects\(\)\.object\(object_id,true\)\);' 'alife_object (id) return'
    $mf = RxOnce $s 'CSE_ALifeDynamicObject \*alife_object\s+\(const CALifeSimulator \*self_, ALife::_OBJECT_ID object_id\)' 'alife_object (id) signature'
    if (-not ($mf.Index -lt $m1.Index -and $m1.Index -lt $m2.Index)) { throw "unexpected order of the anchors" }
    # bottom first
    $new2 = @(
        'CSE_ALifeDynamicObject* coop_obj = self_->objects().object(id, true);',
        "`tif (!coop_obj) coop_obj = coop_carried_item(id); // COOP: items carried by players are not in the registry",
        "`tif (coop_obj) return (coop_obj);",
        "`treturn`t`t`t(self_->objects().object(id,no_assert)); // original behaviour when nothing is found (assert if no_assert is false)"
    ) -join $eol
    $s = $s.Remove($m2.Index, $m2.Length).Insert($m2.Index, $new2)
    $new1 = @(
        'CSE_ALifeDynamicObject* coop_obj = self_->objects().object(object_id, true);',
        "`tif (!coop_obj) coop_obj = coop_carried_item(object_id); // COOP: items carried by players are not in the registry",
        "`treturn`t`t`t(coop_obj);"
    ) -join $eol
    $s = $s.Remove($m1.Index, $m1.Length).Insert($m1.Index, $new1)
    $helper = @'
// COOP: items carried by players are created by Process_spawn and are not in the A-Life object registry in the coop (game_sv_mp has no OnCreate).
// For scripts (alife():object) return the server entity of such an inventory item (coop only, only items that someone carries). The item is really online
// (the clients hold it), so m_bOnline is set: alife():release() then sends GE_DESTROY (its registry branch is for offline registered objects).
static CSE_ALifeDynamicObject* coop_carried_item(ALife::_OBJECT_ID id)
{
	if (IsGameTypeSingle() || !g_pGameLevel || !Level().Server)
		return nullptr;
	CSE_Abstract* e = Level().Server->ID_to_entity(id);
	if (!e || e->ID_Parent == 0xffff || !e->cast_inventory_item())
		return nullptr;
	CSE_ALifeDynamicObject* d = smart_cast<CSE_ALifeDynamicObject*>(e);
	if (d)
		d->m_bOnline = true;
	return d;
}

'@
    $helper = $helper.Replace("`r`n", "`n").Replace("`n", $eol)
    $lineStart = $s.LastIndexOf("`n", $mf.Index) + 1
    $s = $s.Insert($lineStart, $helper)
    Copy-Item $f ($f + '.bak_alifeobject1') -Force
    [System.IO.File]::WriteAllBytes($f, $enc.GetBytes($s))
    Write-Host "OK: alife():object finds carried items in the coop (backup .bak_alifeobject1)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
