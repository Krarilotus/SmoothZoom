-- Assembly for Smooth Zoom. Every name in capitals is a value the module passes in
-- (core.allocateAssembly writes them as constants in front of the script). Labels are plain
-- global names with a per-script prefix, so no script depends on fasm's local-label rules.

local T = {}

-- Replaces `call renderMap`. Runs before the map is drawn: takes the time, lets lua step the
-- zoom when the wheel moved, an animation runs or the Z key switched the game's zoom, latches
-- "zoomed this frame" and works out where the mouse is on the map picture. Zoomed out past the
-- game's zoomed-out view, the top of the map surface is cleared to black first: rows the game
-- leaves out there (see T.rows) would otherwise keep old pictures. Then it goes on into
-- renderMap, which returns to the game's call site.
T.pre = [[
  pushad
  call dword [TIMEGET]
  mov [D_NOW], eax
  mov dword [D_MAPFRAME], 1
  mov eax, [VPZOOM]
  cmp eax, [D_LASTFLAG]
  jne pre_step
  mov eax, [D_WHEEL]
  or eax, [D_NEEDSTEP]
  jz pre_nostep
pre_step:
  call PAD
pre_nostep:
  xor eax, eax
  cmp dword [D_RFIX], 0x10000
  setne al
  mov [D_ACTIVE], eax
  mov eax, [MOUSEX]
  imul dword [D_RFIX]
  shrd eax, edx, 16
  mov [D_SMX], eax
  mov eax, [MOUSEY]
  imul dword [D_RFIX]
  shrd eax, edx, 16
  mov [D_SMY], eax
  cmp dword [D_RFIX], 0x10000
  jbe pre_noclear
  mov ecx, [D_CLEARDW]
  mov edi, [SURFPTR]
  test edi, edi
  jz pre_noclear
  test ecx, ecx
  jz pre_noclear
  xor eax, eax
  cld
  rep stosd
pre_noclear:
  popad
  jmp RENDERMAP
]]

-- Replaces `call renderDisplayElements` right after the map. While magnified it is skipped
-- here and called after the picture was enlarged (T.ucall), so these screen texts stay sharp.
T.rde = [[
  cmp dword [D_ACTIVE], 0
  jne rde_skip
  jmp RDE
rde_skip:
  ret
]]

-- Replaces `call updateBuildingPreviewPosition`, which comes after everything other modules
-- draw on the map in the frame hooks before it. While magnified: enlarge the picture, then
-- draw the display elements that were held back. Then the game's call goes on as before.
T.ucall = [[
  cmp dword [D_ACTIVE], 0
  je uc_go
  pushad
  call UPSCALE
  call RDE
  popad
uc_go:
  jmp UBPPFN
]]

-- Enlarges the top-left (width / zoom) x (height / zoom) of the visible map picture to the
-- whole map area, in place on the map surface. Rows go bottom-up: every source row a result
-- row needs lies at or above it, so nothing is read after it was overwritten (the line
-- buffers keep the two source rows in use). Smooth: bilinear in 5-bit steps on the colour
-- fields spread out in a dword (565: 0x07E0F81F, 555: 0x03E07C1F, the 1555 alpha bit is
-- taken from the nearest pixel). Sharp: the nearest pixel, right to left in each row.
T.upscale = [[
  mov ebp, [RESX]
  mov ebx, [RESY]
  cmp dword [HUDFLAG], 2
  je us_full
  sub ebx, 0x80
us_full:
  cmp ebp, 1
  jl us_done
  cmp ebp, 4056
  jg us_done
  cmp ebx, 1
  jl us_done
  cmp ebx, 2040
  jg us_done
  cmp dword [D_RFIX], 0x10000
  je us_done
  cmp dword [D_RFIX], 0x40000
  ja us_done
  mov [D_UW], ebp
  mov [D_UH], ebx
  mov edi, [SURFPTR]
  test edi, edi
  jz us_done
  mov eax, [CAMY]
  imul eax, eax, 0x1FB0
  add edi, eax
  mov eax, [CAMX]
  lea edi, [edi+eax*2]
  mov [D_UBASE], edi
  mov dword [D_UMASK], 0x07E0F81F
  mov dword [D_UROUND], 0x02008010
  mov dword [D_UALPHA], 0
  mov dword [D_UA31], 0
  cmp dword [COLORMODE], 0x565
  je us_cols
  mov dword [D_UMASK], 0x03E07C1F
  mov dword [D_UROUND], 0x02004010
  mov dword [D_UALPHA], 0x8000
  mov dword [D_UA31], 0x80000000
us_cols:
  xor ecx, ecx
  xor edx, edx
us_colloop:
  mov eax, edx
  shr eax, 16
  add eax, eax
  mov [COLOFF+ecx*4], eax
  mov eax, edx
  shr eax, 11
  and eax, 31
  mov [COLW+ecx*4], eax
  add edx, [D_RFIX]
  inc ecx
  cmp ecx, ebp
  jb us_colloop
  cmp dword [D_RFIX], 0x10000
  ja ds_start
  cmp dword [D_SMOOTH], 0
  je us_near
  mov dword [D_UCACHED], 0xFFFFFFFE
  mov dword [D_ULA], LINE0
  mov dword [D_ULB], LINE1
  mov eax, [D_UH]
  dec eax
  mov [D_UDY], eax
us_row:
  mov eax, [D_UDY]
  mul dword [D_RFIX]
  mov ecx, eax
  shr ecx, 16
  shr eax, 11
  and eax, 31
  mov [D_UWY], eax
  mov edx, 32
  sub edx, eax
  mov [D_UWYC], edx
  cmp ecx, [D_UCACHED]
  je us_have
  mov eax, [D_UCACHED]
  dec eax
  cmp ecx, eax
  jne us_both
  mov eax, [D_ULA]
  mov edx, [D_ULB]
  mov [D_ULB], eax
  mov [D_ULA], edx
  mov [D_UCACHED], ecx
  mov eax, ecx
  mov edx, [D_ULA]
  call us_hpass
  jmp us_have
us_both:
  mov [D_UCACHED], ecx
  mov eax, ecx
  mov edx, [D_ULA]
  call us_hpass
  mov eax, [D_UCACHED]
  inc eax
  mov edx, [D_ULB]
  call us_hpass
us_have:
  mov edi, [D_UDY]
  imul edi, edi, 0x1FB0
  add edi, [D_UBASE]
  mov esi, [D_ULA]
  mov ebx, [D_ULB]
  xor ecx, ecx
us_vloop:
  mov eax, [esi+ecx*4]
  mov edx, eax
  and edx, [D_UA31]
  and eax, [D_UMASK]
  imul eax, [D_UWYC]
  mov ebp, [ebx+ecx*4]
  and ebp, [D_UMASK]
  imul ebp, [D_UWY]
  add eax, ebp
  add eax, [D_UROUND]
  shr eax, 5
  and eax, [D_UMASK]
  mov ebp, eax
  shr ebp, 16
  or eax, ebp
  shr edx, 16
  or eax, edx
  mov [edi+ecx*2], ax
  inc ecx
  cmp ecx, [D_UW]
  jb us_vloop
  dec dword [D_UDY]
  jns us_row
us_done:
  ret

us_hpass:
  push ebx
  push esi
  push edi
  push ebp
  mov esi, eax
  imul esi, esi, 0x1FB0
  add esi, [D_UBASE]
  mov edi, edx
  xor ecx, ecx
us_hloop:
  mov ebx, [COLOFF+ecx*4]
  movzx eax, word [esi+ebx]
  movzx edx, word [esi+ebx+2]
  mov ebp, eax
  and ebp, [D_UALPHA]
  shl ebp, 16
  mov ebx, eax
  shl ebx, 16
  or eax, ebx
  and eax, [D_UMASK]
  mov ebx, edx
  shl ebx, 16
  or edx, ebx
  and edx, [D_UMASK]
  mov ebx, [COLW+ecx*4]
  imul edx, ebx
  neg ebx
  add ebx, 32
  imul eax, ebx
  add eax, edx
  add eax, [D_UROUND]
  shr eax, 5
  and eax, [D_UMASK]
  or eax, ebp
  mov [edi+ecx*4], eax
  inc ecx
  cmp ecx, [D_UW]
  jb us_hloop
  pop ebp
  pop edi
  pop esi
  pop ebx
  ret

us_near:
  mov eax, [D_UH]
  dec eax
  mov [D_UDY], eax
us_nrow:
  mov eax, [D_UDY]
  mul dword [D_RFIX]
  shr eax, 16
  imul esi, eax, 0x1FB0
  add esi, [D_UBASE]
  mov edi, [D_UDY]
  imul edi, edi, 0x1FB0
  add edi, [D_UBASE]
  mov ecx, [D_UW]
us_nloop:
  dec ecx
  mov ebx, [COLOFF+ecx*4]
  mov ax, [esi+ebx]
  mov [edi+ecx*2], ax
  test ecx, ecx
  jnz us_nloop
  dec dword [D_UDY]
  jns us_nrow
  ret

; ---- shrinking (zoom below the game's zoomed-out view): rows top-down, each source row a
; result row needs lies at or below it, so it is read before anything overwrites it.
ds_start:
  cmp dword [D_SMOOTH], 0
  je ds_near
  mov dword [D_UCACHED], 0xFFFFFFFE
  mov dword [D_ULA], LINE0
  mov dword [D_ULB], LINE1
  mov dword [D_UDY], 0
ds_row:
  mov eax, [D_UDY]
  mul dword [D_RFIX]
  mov ecx, eax
  shr ecx, 16
  shr eax, 11
  and eax, 31
  mov [D_UWY], eax
  mov edx, 32
  sub edx, eax
  mov [D_UWYC], edx
  cmp ecx, [D_UCACHED]
  je ds_have
  mov eax, [D_UCACHED]
  inc eax
  cmp ecx, eax
  jne ds_both
  mov eax, [D_ULA]
  mov edx, [D_ULB]
  mov [D_ULB], eax
  mov [D_ULA], edx
  mov [D_UCACHED], ecx
  lea eax, [ecx+1]
  mov edx, [D_ULB]
  call us_hpass
  jmp ds_have
ds_both:
  mov [D_UCACHED], ecx
  mov eax, ecx
  mov edx, [D_ULA]
  call us_hpass
  mov eax, [D_UCACHED]
  inc eax
  mov edx, [D_ULB]
  call us_hpass
ds_have:
  mov edi, [D_UDY]
  imul edi, edi, 0x1FB0
  add edi, [D_UBASE]
  mov esi, [D_ULA]
  mov ebx, [D_ULB]
  xor ecx, ecx
ds_vloop:
  mov eax, [esi+ecx*4]
  mov edx, eax
  and edx, [D_UA31]
  and eax, [D_UMASK]
  imul eax, [D_UWYC]
  mov ebp, [ebx+ecx*4]
  and ebp, [D_UMASK]
  imul ebp, [D_UWY]
  add eax, ebp
  add eax, [D_UROUND]
  shr eax, 5
  and eax, [D_UMASK]
  mov ebp, eax
  shr ebp, 16
  or eax, ebp
  shr edx, 16
  or eax, edx
  mov [edi+ecx*2], ax
  inc ecx
  cmp ecx, [D_UW]
  jb ds_vloop
  mov eax, [D_UDY]
  inc eax
  mov [D_UDY], eax
  cmp eax, [D_UH]
  jb ds_row
  ret

ds_near:
  mov dword [D_UDY], 0
ds_nrow:
  mov eax, [D_UDY]
  mul dword [D_RFIX]
  shr eax, 16
  imul esi, eax, 0x1FB0
  add esi, [D_UBASE]
  mov edi, [D_UDY]
  imul edi, edi, 0x1FB0
  add edi, [D_UBASE]
  xor ecx, ecx
ds_nloop:
  mov ebx, [COLOFF+ecx*4]
  mov ax, [esi+ebx]
  mov [edi+ecx*2], ax
  inc ecx
  cmp ecx, [D_UW]
  jb ds_nloop
  mov eax, [D_UDY]
  inc eax
  mov [D_UDY], eax
  cmp eax, [D_UH]
  jb ds_nrow
  ret
]]

-- Wraps setupViewport(x, y, width, height), the per-resolution table of how many tiles and
-- rows the map draws, where its middle is and how fast it scrolls. Before the game's code runs
-- the fields get back the game's own last values (D_BASE), so the game sees exactly what it
-- would without the zoom, also in fields a branch does not write; afterwards D_BASE takes the
-- game's new values. Then, while zoomed, the fields are made smaller for the zoom: fewer tiles,
-- the middle moved, scrolling slower by the zoom. At 100 % the game's own values stay. Then
-- the camera is clamped again for the new size.
T.setup = [[
  push ecx
  mov eax, [D_BASE+0]
  mov [ecx+0x88], eax
  mov eax, [D_BASE+4]
  mov [ecx+0x8C], eax
  mov eax, [D_BASE+8]
  mov [ecx+0xAC], eax
  mov eax, [D_BASE+12]
  mov [ecx+0xB0], eax
  mov eax, [D_BASE+16]
  mov [ecx+0xA4], eax
  mov eax, [D_BASE+20]
  mov [ecx+0xA8], eax
  mov eax, [D_BASE+24]
  mov [SC2C], eax
  mov eax, [D_BASE+28]
  mov [SC30], eax
  mov eax, [D_BASE+32]
  mov [SC34], eax
  push dword [esp+0x14]
  push dword [esp+0x14]
  push dword [esp+0x14]
  push dword [esp+0x14]
  call sw_tramp
  pop ecx
  push ebx
  push esi
  push edi
  push ebp
  mov eax, [ecx+0x88]
  mov [D_BASE+0], eax
  mov eax, [ecx+0x8C]
  mov [D_BASE+4], eax
  mov eax, [ecx+0xAC]
  mov [D_BASE+8], eax
  mov eax, [ecx+0xB0]
  mov [D_BASE+12], eax
  mov eax, [ecx+0xA4]
  mov [D_BASE+16], eax
  mov eax, [ecx+0xA8]
  mov [D_BASE+20], eax
  mov eax, [SC2C]
  mov [D_BASE+24], eax
  mov eax, [SC30]
  mov [D_BASE+28], eax
  mov eax, [SC34]
  mov [D_BASE+32], eax
  mov dword [D_CLIPADD], 0
  cmp dword [D_RFIX], 0x10000
  je sw_out
  mov esi, 1
  cmp dword [ecx+0x90], 0
  je sw_f1
  mov esi, 2
sw_f1:
  mov eax, [esp+0x1C]
  mov ebp, eax
  mul dword [D_RFIX]
  shrd eax, edx, 16
  add eax, 2
  sub ebp, eax
  mov eax, [esp+0x20]
  mov edi, eax
  mul dword [D_RFIX]
  shrd eax, edx, 16
  add eax, 2
  sub edi, eax
  mov eax, ebp
  sar eax, 5
  imul eax, esi
  mov edx, [D_BASE]
  sub edx, eax
  cmp edx, 4
  jge sw_88a
  mov edx, 4
sw_88a:
  cmp edx, 220
  jle sw_88
  mov edx, 220
sw_88:
  mov [ecx+0x88], edx
  mov eax, edi
  sar eax, 3
  imul eax, esi
  mov edx, [D_BASE+4]
  sub edx, eax
  cmp edx, 4
  jge sw_8c
  mov edx, 4
sw_8c:
  cmp edx, 400
  jle sw_8c2
  mov edx, 400
sw_8c2:
  mov [ecx+0x8C], edx
  lea eax, [ebp+32]
  sar eax, 6
  imul eax, esi
  mov edx, [D_BASE+8]
  sub edx, eax
  mov [ecx+0xAC], edx
  lea eax, [edi+8]
  sar eax, 4
  imul eax, esi
  mov edx, [D_BASE+12]
  sub edx, eax
  mov [ecx+0xB0], edx
  lea eax, [ebp+edi*2+32]
  sar eax, 6
  imul eax, esi
  mov edx, [D_BASE+16]
  sub edx, eax
  mov [ecx+0xA4], edx
  mov eax, ebp
  sub eax, edi
  sub eax, edi
  add eax, 32
  sar eax, 6
  imul eax, esi
  add eax, [D_BASE+20]
  mov [ecx+0xA8], eax
  test edi, edi
  jns sw_noclip
  mov eax, edi
  neg eax
  imul eax, esi
  add eax, 32
  mov [D_CLIPADD], eax
sw_noclip:
  mov eax, [D_BASE+24]
  imul eax, [D_RFIX]
  add eax, 0x8000
  sar eax, 16
  cmp eax, 1
  jge sw_s0
  mov eax, 1
sw_s0:
  mov [SC2C], eax
  mov eax, [D_BASE+28]
  imul eax, [D_MFIX]
  add eax, 0x8000
  sar eax, 16
  cmp eax, 1
  jge sw_s1
  mov eax, 1
sw_s1:
  mov [SC30], eax
  mov eax, [D_BASE+32]
  imul eax, [D_RFIX]
  add eax, 0x8000
  sar eax, 16
  cmp eax, 1
  jge sw_s2
  mov eax, 1
sw_s2:
  mov [SC34], eax
  push ecx
  call MAPSIZE
  pop ecx
sw_out:
  pop ebp
  pop edi
  pop esi
  pop ebx
  ret 0x10
sw_tramp:
  mov eax, [esp+4]
  mov edx, [esp+0xC]
  jmp SETUPFN+8
]]

-- In updateBuildingPreviewPosition(x, y), after its own "is the mouse on the map / on a menu
-- part" tests (which stay in screen pixels): turn x and y into map-picture pixels for
-- everything after, which is all about tiles. ebp holds y there too.
T.ubpp = [[
  push eax
  push edx
  mov eax, [esp+0x44]
  sub eax, [esi+RECTL]
  imul dword [D_RFIX]
  shrd eax, edx, 16
  add eax, [esi+RECTL]
  mov [esp+0x44], eax
  mov eax, [esp+0x48]
  sub eax, [esi+RECTT]
  imul dword [D_RFIX]
  shrd eax, edx, 16
  add eax, [esi+RECTT]
  mov [esp+0x48], eax
  mov ebp, eax
  pop edx
  pop eax
  xor ecx, ecx
  cmp [esi], ecx
  jne UB_TARGET
  jmp UB_BACK
]]

-- The game's wheel handler. Over the map in a game (no dialog open), with Shift held (or always,
-- in "wheel" mode) the wheel goes to the zoom and the game gets no wheel at all, so its
-- "wheel jumps to the keeps" (ViewToKeeps) does not fire. Otherwise the game gets it as before.
T.wheel = [[
  movsx eax, word [esp+4]
  cmp dword [D_INMAP], 0
  je wh_pass
  cmp dword [VPMOUSE], 0
  je wh_pass
  cmp dword [MODAL], 0
  jne wh_pass
  cmp dword [D_WHEELMODE], 0
  jne wh_take
  push eax
  push ecx
  push 0x10
  call dword [GETASYNC]
  test ax, 0x8000
  pop ecx
  pop eax
  jz wh_pass
wh_take:
  add [D_WHEEL], eax
  mov word [ecx+WHEELOFF], 0
  ret 4
wh_pass:
  mov ax, [esp+4]
  mov [ecx+WHEELOFF], ax
  ret 4
]]

-- esi = a box of four dwords (left, top, right, bottom) in the game's own map coordinates
-- for 100 %, edi = where the same box goes for the magnified picture.
T.calcbox = [[
  push eax
  push ebx
  push ecx
  push edx
  mov ebx, [CAMX]
  mov ecx, [CAMY]
  cmp dword [VPZOOM], 0
  je cb_in
  add ebx, ebx
  add ecx, ecx
cb_in:
  mov eax, [esi]
  sub eax, ebx
  imul dword [D_RFIX]
  shrd eax, edx, 16
  add eax, ebx
  mov [edi], eax
  mov eax, [esi+4]
  sub eax, ecx
  imul dword [D_RFIX]
  shrd eax, edx, 16
  add eax, ecx
  mov [edi+4], eax
  mov eax, [esi+8]
  sub eax, ebx
  imul dword [D_RFIX]
  shrd eax, edx, 16
  add eax, ebx
  mov [edi+8], eax
  mov eax, [esi+12]
  sub eax, ecx
  imul dword [D_RFIX]
  shrd eax, edx, 16
  add eax, ecx
  mov [edi+12], eax
  pop edx
  pop ecx
  pop ebx
  pop eax
  ret
]]

-- Entry of a function that reads the drag box or the click box: fill the magnified copy,
-- run the instructions the jump replaced (RELOC, filled in by the module), go on.
T.boxEntry = [[
  push esi
  push edi
  mov esi, BOXSRC
  mov edi, BOXDST
  call CALCBOX
  pop edi
  pop esi
RELOC
  jmp BOXBACK
]]

-- Replaces `call moveOverlappingMenuPartsToMapSurface`, the last thing drawn on the map before
-- the frame is shown: the zoom label, a dark box with "150%", right above the minimap's right
-- corner (bottom right of the screen without the menu).
T.label = [[
  call MOMPFN
  mov eax, [D_MAPFRAME]
  mov [D_INMAP], eax
  test eax, eax
  je lb_ret
  mov dword [D_MAPFRAME], 0
  cmp dword [D_LABELON], 0
  je lb_ret
  cmp dword [MODAL], 0
  jne lb_ret
  pushad
  mov ebp, [RESX]
  mov ebx, [RESY]
  cmp dword [HUDFLAG], 2
  je lb_full
  sub ebx, 0x80
lb_full:
  lea eax, [ebp-8]
  lea edx, [ebx-6]
  cmp dword [HUDFLAG], 2
  je lb_pos
  mov ecx, [MMSTATE+0x28]
  add ecx, [MMSTATE+0x20]
  mov esi, [MMSTATE+0x2C]
  cmp ecx, 64
  jl lb_pos
  cmp ecx, ebp
  jg lb_pos
  cmp esi, 32
  jl lb_pos
  mov eax, ecx
  lea edx, [esi-2]
lb_pos:
  lea ecx, [ebx-2]
  cmp edx, ecx
  jle lb_b
  mov edx, ecx
lb_b:
  add eax, [CAMX]
  add edx, [CAMY]
  mov [D_LR], eax
  mov [D_LB], edx
  sub eax, [D_LABELW]
  mov [D_LL], eax
  sub edx, 20
  mov [D_LT], edx
  mov dword [PENTARGET], 1
  push 10
  push dword [D_LB]
  push dword [D_LR]
  push dword [D_LT]
  push dword [D_LL]
  mov ecx, PENCIL
  call BOXFN
  mov dword [PENTARGET], 0
  mov dword [TEXTTARGET], 1
  push 0
  push 0
  push 0x12
  push 0
  push 0xFFFFFF
  push 0
  mov eax, [D_LT]
  add eax, 4
  push eax
  mov eax, [D_LL]
  add eax, 6
  push eax
  push D_LABELSTR
  mov ecx, TEXTMGR
  call TEXTFN
  mov dword [TEXTTARGET], 0
  popad
lb_ret:
  ret
]]


-- Replaces renderMap's `call setMapSurfaceHeightRange(top, bottom)`: while the map is drawn
-- taller than the screen (zoomed out past the zoomed-out view), the bottom goes down with it.
T.clip = [[
  push eax
  mov eax, [D_CLIPADD]
  add [esp+0xC], eax
  pop eax
  jmp CLIPFN
]]

-- In renderMap where the first table index is stored (`mov ecx, ebx / mov [esp+0x40], edx`):
-- zoomed out past the zoomed-out view, stop the rows before the screen-to-tile table of this
-- map turn runs out (every row moves 200 or 201 entries on, a row reads up to tiles-per-row
-- entries past it). Reading past it is what crashes the game when it draws too many rows.
T.rows = [[
  mov ecx, ebx
  mov [esp+0x40], edx
  cmp dword [D_RFIX], 0x10000
  jbe rw_back
  push eax
  push ecx
  push edx
  mov eax, [ORIENT]
  mov ecx, 8
  cmp eax, 6
  jne rw_n6
  mov ecx, 0x13A18
  jmp rw_got
rw_n6:
  cmp eax, 4
  jne rw_n4
  mov ecx, 0x27428
  jmp rw_got
rw_n4:
  cmp eax, 2
  jne rw_got
  mov ecx, 0x3AE38
rw_got:
  add ecx, 80400 - 420
  sub ecx, edx
  sub ecx, [ebx+0x88]
  sub ecx, 16
  mov eax, ecx
  cdq
  mov ecx, 201
  idiv ecx
  test eax, eax
  jge rw_pos
  xor eax, eax
rw_pos:
  cmp [esp+0x68], eax
  jle rw_done
  mov [esp+0x68], eax
rw_done:
  pop edx
  pop ecx
  pop eax
rw_back:
  jmp ROWSBACK
]]

return T
