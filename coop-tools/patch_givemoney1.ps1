# patch_givemoney1.ps1 -- script money rewards (give_money) never reach a player in the coop.
# In the coop the real balance is game_PlayerState::money_for_round; the client UI copies it into the actor on every sync (game_cl_freemp), so the local
# set_money() of give_money is overwritten at once (the order payment message arrived, the balance stayed 0). Fix: on the HOST, give_money for a PLAYER actor
# goes through game_sv_freemp::AddMoneyToPlayer (the same path as the trade). NPCs and solo are unchanged.
# Engine: xrGame/script_game_object_inventory_owner.cpp. ASCII only. Nothing is written unless EVERY anchor matches exactly once. Backup .bak_givemoney1
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$fGo = 'B:\dev\cop-engine\engine\src\xrGame\script_game_object_inventory_owner.cpp'

function CountOf($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
function LineEndPos($s, $idx) { $i = $s.IndexOf("`n", $idx); if ($i -lt 0) { return $s.Length } else { return $i + 1 } }
function EolAt($s, $idx) { $e = $s.IndexOf("`n", $idx); if ($e -gt 0 -and $s[$e - 1] -eq "`r") { return "`r`n" } else { return "`n" } }
function Once($s, $anchor) {
    $c = CountOf $s $anchor
    if ($c -ne 1) { throw ("anchor matches=" + $c + " (need 1): " + $anchor) }
    return $s.IndexOf($anchor, [System.StringComparison]::Ordinal)
}
function InsAfterLineAt($s, $i, $block) {
    $eol = EolAt $s $i
    $pos = LineEndPos $s $i
    $blk = $block.Replace("`r`n", "`n"); if (-not $blk.EndsWith("`n")) { $blk += "`n" }
    return $s.Insert($pos, $blk.Replace("`n", $eol))
}

try {
    if (-not (Test-Path $fGo)) { throw "missing file: $fGo" }
    $s = $enc.GetString([System.IO.File]::ReadAllBytes($fGo))
    if ((CountOf $s 'COOP: give_money for a player') -ne 0) { throw "patch already applied?" }
    # 1) the body of GiveMoney
    $sig = 'void CScriptGameObject::GiveMoney(int money)'
    $iSig = Once $s $sig
    $iBr = $s.IndexOf('{', $iSig, [System.StringComparison]::Ordinal)
    if ($iBr -lt 0 -or ($iBr - $iSig) -gt ($sig.Length + 6)) { throw "opening brace not found right after GiveMoney" }
    $body = @(
        "`t// COOP: give_money for a player actor on the host: the real balance is game_PlayerState::money_for_round (the client UI overwrites the actor's money with it),",
        "`t// so a local set_money() is lost. Go through the server path used by the trade. NPCs and solo are unchanged.",
        "`tif (!IsGameTypeSingle() && OnServer() && Level().Server && smart_cast<CActor*>(&object()))",
        "`t{",
        "`t`tif (game_sv_freemp* coop_srv = smart_cast<game_sv_freemp*>(Level().Server->game))",
        "`t`t{",
        "`t`t`tif (game_PlayerState* coop_ps = coop_srv->get_eid(object().ID()))",
        "`t`t`t{",
        "`t`t`t`tcoop_srv->AddMoneyToPlayer(coop_ps, money);",
        "`t`t`t`treturn;",
        "`t`t`t}",
        "`t`t}",
        "`t}"
    ) -join "`n"
    $s = InsAfterLineAt $s $iBr $body
    # 2) includes after Level.h
    $incAnchor = '#include "Level.h"'
    $iInc = Once $s $incAnchor
    $s = InsAfterLineAt $s $iInc ('#include "xrServer.h" // COOP' + "`n" + '#include "FreeMP/game_sv_freemp.h" // COOP')
    Copy-Item $fGo ($fGo + '.bak_givemoney1') -Force
    [System.IO.File]::WriteAllBytes($fGo, $enc.GetBytes($s))
    Write-Host "OK: give_money for a player goes to the server player state (backup script_game_object_inventory_owner.cpp.bak_givemoney1)" -ForegroundColor Green
} catch {
    Write-Host ("FAIL: " + $_.Exception.Message + " -- nothing written") -ForegroundColor Red
}
