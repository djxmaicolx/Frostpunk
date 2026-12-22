/* La página del motor se cambia bajo negro. La capa solo existe mientras
 * dura la entrada y el mismo reloj de menú vigila el foco y la escena. */
- (void)clearMenuFade {
    if(nativeInk && MPVisibility(NInk,false)) nativeInk=NO;
    [menuCurtain removeFromSuperlayer];
    menuCurtain=nil; revealingMenu=NO; curtainDeadline=0;
}
- (void)openModes {
    [self nativeGo:NModes];
    if(nativePage) fprintf(stderr,"[FFMP] NATIVE_BUTTON_OPEN\n");
}
- (void)animateCurtain:(BOOL)reveal at:(double)now {
    revealingMenu=reveal;
    CABasicAnimation *fade=[CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue=reveal?@1:@0; fade.toValue=reveal?@0:@1;
    fade.duration=reveal?.4:.3;
    fade.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    // Mantener negro dos o tres fotogramas mientras se dibuja la página nueva.
    fade.beginTime=[menuCurtain convertTime:now fromLayer:nil]+(reveal?.08:0);
    fade.fillMode=kCAFillModeBackwards;
    curtainDeadline=now+(reveal?.08:0)+fade.duration;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    menuCurtain.opacity=reveal?0:1;
    [menuCurtain addAnimation:fade forKey:@"black"];
    [CATransaction commit];
}
- (void)beginMenuFade {
    if(!self.layer || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        [self openModes]; return;
    }
    if(nativeButton && MPVisibility(NInk,true)) {
        nativeInk=YES; curtainDeadline=CACurrentMediaTime()+.40;
        return;
    }
    menuCurtain=[CALayer layer];
    menuCurtain.backgroundColor=NSColor.blackColor.CGColor;
    menuCurtain.frame=self.bounds;
    menuCurtain.autoresizingMask=kCALayerWidthSizable|kCALayerHeightSizable;
    menuCurtain.zPosition=100;
    [self.layer addSublayer:menuCurtain];
    [self animateCurtain:NO at:CACurrentMediaTime()];
}
- (void)tickMenuFade:(double)now {
    FFMenuSnapshot menu;
    if(!menuActive || self.hidden || !self.window.isKeyWindow || local.room.phase ||
       !MPMain(&menu)) {
        [self clearMenuFade]; return;
    }
    if(nativeInk && !curtainDeadline) { [self clearMenuFade]; return; }
    if(now<curtainDeadline) return;
    if(nativeInk) {
        [self clearMenuFade];
        if(!nativeInk && !nativePage && !self.expanded && !services->guard(YES)) [self openModes];
        return;
    }
    if(revealingMenu) { [self clearMenuFade]; return; }
    if(!nativePage && !self.expanded && !services->guard(YES)) [self openModes];
    if(menuCurtain) [self animateCurtain:YES at:CACurrentMediaTime()];
}
- (void)fadeMenu:(CFTimeInterval)duration {
    if(menuCurtain) return;
    if(!menuActive || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) return;
    CATransition *fade=[CATransition animation];
    fade.type=kCATransitionFade;
    fade.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    fade.duration=duration;
    [self.layer addAnimation:fade forKey:@"transition"];
}
- (void)stopSnow {
    [snow removeFromSuperlayer]; snow=nil;
}
- (void)startSnow {
    [self stopSnow];
    if(!menuActive || !useSelector || !self.expanded ||
       NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) return;
    snow=[CAEmitterLayer layer];
    snow.frame=self.bounds;
    snow.masksToBounds=YES;
    snow.emitterShape=kCAEmitterLayerLine;
    CGFloat w=self.bounds.size.width,h=self.bounds.size.height;
    snow.emitterSize=CGSizeMake(w+h*2,1);
    snow.emitterPosition=CGPointMake(w*.5+h*.78,-12);
    NSMutableArray *cells=[NSMutableArray array];
    for(int i=0;i<3;i++) {
        CAEmitterCell *cell=[CAEmitterCell emitterCell];
        NSBitmapImageRep *flake=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
            pixelsWide:128 pixelsHigh:128 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
            isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:512 bitsPerPixel:32];
        uint8_t *pixel=flake.bitmapData;
        for(int y=0;y<128;y++) for(int x=0;x<128;x++) {
            double u=(x-64)*.84-(y-64)*.54,v=(x-64)*.54+(y-64)*.84;
            unsigned char alpha=255*exp(-pow(MAX(0,fabs(u)-30)/14,2)-pow(v/(i==2?10.:6.),2));
            memset(pixel,alpha,4); pixel+=4;
        }
        cell.contents=(__bridge id)flake.CGImage;
        cell.contentsScale=1;
        cell.color=[NSColor colorWithSRGBRed:.8 green:.97 blue:1 alpha:.48].CGColor;
        cell.birthRate=i==0?73:i==1?34:9;
        cell.lifetime=i==0?6:i==1?3.5:2;
        cell.velocity=(i==0?.48:i==1?.86:1.55)*h;
        cell.velocityRange=cell.velocity*.18;
        cell.emissionLongitude=2.57;
        cell.emissionRange=.23;
        cell.scale=(i==0?.067:i==1?.152:.33)*self.selectorScale;
        cell.scaleRange=cell.scale*.5;
        cell.spinRange=.05;
        [cells addObject:cell];
    }
    snow.emitterCells=cells;

    [self.layer addSublayer:snow];
}
