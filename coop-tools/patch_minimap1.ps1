# patch_minimap1.ps1 -- engine (xrGame.dll): the dots of NPCs (green friend, yellow neutral, red enemy) and corpses (grey) on the HUD mini-map work in COOP like in solo.
# FACT (code): in solo, the PDA of the actor finds "contacts" nearby (CPda::feel_touch_new -> CActor::NewPdaContact -> CMapManager::AddRelationLocation), the mini-map draws the dots.
# In coop CActor::NewPdaContact returned at once (if(!IsGameTypeSingle()) return;). The PDA of every player is switched on (game_sv_freemp.cpp sets m_original_owner), so the contacts are found already.
# Now: in coop (FreeMP) a contact that is an NPC or a corpse gets the same dot as in solo. A LIVE other player is NOT a dot (he gets his own icon in the next step).
# The blinking contact icon of the PDA (AnimateContacts) stays solo-only. Solo code path is not changed.
# Needs a REBUILD of xrGame.dll (label minimap1). ASCII only. Backup: actor_communication.cpp.bak_minimap1
$ErrorActionPreference = 'Stop'
$f = "B:\dev\cop-engine\engine\src\xrGame\actor_communication.cpp"
$enc = [System.Text.Encoding]::GetEncoding(28591)
$txt = [System.IO.File]::ReadAllText($f, $enc)
if ($txt.Contains('minimap1')) { throw "already applied (minimap1 is in the file)" }

function Edit-Once($txt, $old, $new, $tag) {
    $n = ([regex]::Matches($txt, [regex]::Escape($old))).Count
    if ($n -ne 1) { throw "FAIL $tag : matches=$n (need 1)" }
    Write-Host "ok: $tag : matches=1"
    return $txt.Replace($old, $new)
}

$nl = "`r`n"
$t  = "`t"
$old1 = ($t + 'if(!IsGameTypeSingle()) return;'), '', ($t + 'bool b_alive = !!pInvOwner->cast_game_object()->cast_entity_alive()->g_Alive();') -join $nl
$new1 = (
 ($t + '// COOP: minimap1. In coop (FreeMP) the PDA contacts give the same dots on the mini-map as in solo (NPC: friend / neutral / enemy, corpse: grey).'),
 ($t + '// A LIVE other player is not a relation dot (he gets his own icon). The blinking contact icon of the PDA stays solo-only.'),
 ($t + 'const bool coop = !IsGameTypeSingle() && IsGameTypeSingleCompatible();'),
 ($t + 'if (!IsGameTypeSingle() && !coop) return;'),
 ($t + 'if (coop)'),
 ($t + '{'),
 ($t + $t + 'CEntityAlive* contact = smart_cast<CEntityAlive*>(pInvOwner);'),
 ($t + $t + 'if (!contact) return;'),
 ($t + $t + 'if (smart_cast<CActor*>(pInvOwner) && contact->g_Alive()) return;'),
 ($t + '}'),
 '',
 ($t + 'bool b_alive = !!pInvOwner->cast_game_object()->cast_entity_alive()->g_Alive();')
) -join $nl
$old2 = ($t + 'if (renderHUD)'), ($t + $t + 'CurrentGameUI()->UIMainIngameWnd->AnimateContacts(b_alive);') -join $nl
$new2 = ($t + 'if (renderHUD && !coop) // COOP: minimap1 (solo only)'), ($t + $t + 'CurrentGameUI()->UIMainIngameWnd->AnimateContacts(b_alive);') -join $nl

$txt = Edit-Once $txt $old1 $new1 'NewPdaContact: the guard'
$txt = Edit-Once $txt $old2 $new2 'NewPdaContact: the contact icon'
Copy-Item $f "$f.bak_minimap1" -Force
[System.IO.File]::WriteAllText($f, $txt, $enc)
$chk = [System.IO.File]::ReadAllText($f, $enc)
$c1 = ([regex]::Matches($chk, [regex]::Escape('minimap1'))).Count
$c2 = ([regex]::Matches($chk, [regex]::Escape('AddRelationLocation'))).Count
if ($c1 -ne 2 -or $c2 -ne 1) { Write-Host "CHECK FAILED: minimap1=$c1 (need 2) AddRelationLocation=$c2 (need 1)" -ForegroundColor Red }
else { Write-Host "DONE: actor_communication.cpp patched. Now rebuild xrGame.dll (label minimap1). Backup: actor_communication.cpp.bak_minimap1" -ForegroundColor Green }
