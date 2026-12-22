/* Prueba de la biblioteca de distribución. Los estados de UIButton son simulados. */
static void fixtureBytes(uintptr_t address,const void *bytes,size_t n) {
    memory[@(address).stringValue]=[NSData dataWithBytes:bytes length:n];
}
static void fixturePointer(uintptr_t address,uintptr_t value) {
    fixtureBytes(address,&value,8);
}
static void testNativeButton(NSView<FFCityMod> *mp,FFOverlayView *parent) {
    NSMutableDictionary *saved=memory;
    memory=[saved mutableCopy];
    const uintptr_t root=0xd00000,btn=0xd01000,other=0xd02000;
    fixturePointer(0x9500a8,0xd03000);
    fixturePointer(0xd03000,root);
    fixturePointer(root,0x1019057c0);
    fixtureBytes(0x1019057b0,(uintptr_t[]){0,0x101906018},16);
    fixturePointer(root+0x1d8,0xd04000);
    fixtureBytes(0xd04000,"EXT_MAIN_MENU_PANEL",sizeof("EXT_MAIN_MENU_PANEL"));
    storeInt(root+0x270,9);
    fixturePointer(root+0x220,other);
    fixturePointer(root+0x228,btn);
    fixtureBytes(other+0x230,(uintptr_t[]){root,0,btn},24);
    fixtureBytes(btn+0x230,(uintptr_t[]){root,other,0},24);
    fixturePointer(btn,0x10190f728);
    fixtureBytes(0x10190f718,(uintptr_t[]){0,0x10190fb40},16);
    fixturePointer(btn+0x1d8,0xd05000);
    fixtureBytes(0xd05000,"FFMP_LOBBY_BUTTON",sizeof("FFMP_LOBBY_BUTTON"));
    id<MPTesting> tick=(id<MPTesting>)mp;
    storeInt(btn+0x270,0x219);
    [tick menuTick];
    assert(!mp.expanded && ![parent hitTest:NSMakePoint(615,309)]);
    storeInt(btn+0x270,0x279);
    [tick menuTick]; assert(!mp.expanded);
    storeInt(btn+0x270,0x259);
    [tick menuTick]; finishFade(mp); assert(mp.expanded && [[mp valueForKey:@"screen"] isEqual:@"modes"]);
    [mp dismiss]; [tick menuTick]; assert(!mp.expanded);
    storeInt(btn+0x270,0x219);
    [tick menuTick]; finishFade(mp); assert(mp.expanded);
    [mp dismiss]; [tick menuTick];
    storeInt(btn+0x270,0x249);
    [tick menuTick]; assert(!mp.expanded); // Soltar fuera.
    storeInt(0x940000,91); [tick menuTick];
    storeInt(btn+0x270,0x219);
    storeInt(0x940000,88); [tick menuTick]; assert(!mp.expanded);
    fixtureBytes(btn+0x230,(uintptr_t[]){root,other,btn},24);
    [tick menuTick]; assert(!mp.expanded && [parent hitTest:NSMakePoint(615,309)]==mp);
    memory=saved;
    [tick menuTick];
    fprintf(stderr,"PASS native menu button, release, reopen, cancel, panel return and fallback\n");
}
