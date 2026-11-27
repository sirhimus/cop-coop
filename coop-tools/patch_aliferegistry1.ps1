# patch_aliferegistry1.ps1 -- alife():give_info(0, ...) did nothing in the coop: the A-Life info registry entry of an entity is created only when the entity
# spawns ONLINE (CALifeRegistryWrapper::objects). The solo hero (id 0) stays offline now, so AlifeGiveInfo found no entry and returned silently, has_alife_info() stayed false
# (found by the orders diagnostic: "has guide info: false" right after the dev switch gave it). Fix: AlifeGiveInfo creates the entry on demand, COOP ONLY (not in the solo game),
# and only for an existing A-Life object. Side effect (intended): the infos global_dialogs / level_changer_icons given to entity 0 at the host init finally stick.
# Engine: xrGame/alife_simulator_script.cpp (CRLF). ASCII only. Nothing is written unless the anchors match. Backup .bak_aliferegistry1
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$f = 'B:\dev\cop-engine\engine\src\xrGame\alife_simulator_script.cpp'
function CountOf($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
try {
    if (-not (Test-Path $f)) { throw "missing file: $f" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($f))
    if ((CountOf $s 'COOP: the A-Life info registry entry') -ne 0) { throw "patch already applied?" }
    $a = 'void AlifeGiveInfo(const CALifeSimulator *alife'
    if ((CountOf $s $a) -ne 1) { throw ("anchor matches=" + (CountOf $s $a) + " (need 1): " + $a) }
    $iFn = $s.IndexOf($a, [System.StringComparison]::Ordinal)
    $iIf = $s.IndexOf('if (!known_info)', $iFn, [System.StringComparison]::Ordinal)
    if ($iIf -lt 0 -or ($iIf - $iFn) -gt 400) { throw "if (!known_info) not found right after AlifeGiveInfo" }
    $eol = "`n"; $nlPos = $s.IndexOf("`n", $iFn); if ($nlPos -gt 0 -and $s[$nlPos - 1] -eq "`r") { $eol = "`r`n" }
    $lineStart = $s.LastIndexOf("`n", $iIf) + 1
    $blk = @'
	// COOP: the A-Life info registry entry of an entity is created only when it spawns online (CALifeRegistryWrapper::objects). The solo hero (id 0) stays
	// offline in the coop (coop_ghost_online 0), so alife():give_info(0, ...) did nothing and has_alife_info() stayed false. Create the entry on demand (coop only).
	if (!known_info && !IsGameTypeSingle() && alife->objects().object(id, true))
	{
		KNOWN_INFO_VECTOR new_info;
		alife->registry().get<CInfoPortionRegistry>().add(id, new_info, true);
		known_info = alife->registry().get<CInfoPortionRegistry>().object(id, true);
	}
'@
    $blk = $blk.Replace("`r`n", "`n"); if (-not $blk.EndsWith("`n")) { $blk += "`n" }
    $s = $s.Insert($lineStart, $blk.Replace("`n", $eol))
    Copy-Item $f ($f + '.bak_aliferegistry1') -Force
    [System.IO.File]::WriteAllBytes($f, $enc.GetBytes($s))
    Write-Host "OK: AlifeGiveInfo creates the info registry entry on demand in the coop (backup .bak_aliferegistry1)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
