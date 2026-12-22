/* Dibujo vectorial propio de la vista de ciudad. Coordenadas AppKit, origen inferior. */
#import <Cocoa/Cocoa.h>

static NSColor *FFSilver(CGFloat alpha) {
    return [NSColor colorWithRed:.94 green:.96 blue:.98 alpha:alpha];
}
static NSColor *FFIce(CGFloat alpha) {
    return [NSColor colorWithRed:.51 green:.86 blue:1 alpha:alpha];
}
static NSColor *FFInk(CGFloat alpha) {
    return [NSColor colorWithRed:.022 green:.054 blue:.098 alpha:alpha];
}
static void FFStroke(NSBezierPath *path, NSColor *color, CGFloat width) {
    [color setStroke]; path.lineWidth=width; [path stroke];
}
static NSBezierPath *FFFacet(NSRect r, CGFloat cut) {
    CGFloat l=NSMinX(r), b=NSMinY(r), t=NSMaxY(r), x=NSMaxX(r), m=NSMidY(r);
    NSPoint points[]={{l,m},{l+cut,t},{x-cut,t},{x,m},{x-cut,b},{l+cut,b}};
    NSBezierPath *path=[NSBezierPath bezierPath];
    [path appendBezierPathWithPoints:points count:6]; [path closePath];
    return path;
}
static void FFDiamond(CGFloat x, CGFloat y, CGFloat radius) {
    [FFFacet(NSMakeRect(x-radius,y-radius,2*radius,2*radius),radius) fill];
}

/* Referencias de ciudad E10274 y E10276. La zona de entrada se calcula aparte. */
static void FFDrawHammer(NSRect face, BOOL open) {
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *transform=[NSAffineTransform transform];
    [transform translateXBy:NSMidX(face) yBy:NSMidY(face)];
    [transform scaleBy:face.size.width/27]; [transform concat];
    NSBezierPath *ring=[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(-13,-13,26,26)];
    [FFInk(open?.66:.43) setFill]; [ring fill];
    FFStroke(ring,open?FFIce(.93):FFSilver(.38),.95);
    NSBezierPath *inner=[NSBezierPath bezierPath];
    for (int i=0;i<96;i++) {
        CGFloat angle=i*M_PI/48, radius=9.55-.42*cos(8*angle);
        NSPoint p=NSMakePoint(radius*cos(angle),radius*sin(angle));
        if (i) [inner lineToPoint:p]; else [inner moveToPoint:p];
    }
    [inner closePath];
    FFStroke(inner,FFSilver(open?.72:.42),.72);
    [FFSilver(open?1:.8) setFill];
    FFDiamond(19,0,1.75); FFDiamond(16.6,2.1,1.1); FFDiamond(16.6,-2.1,1.1);
    /* Cabeza biselada y mango con virola. */
    NSAffineTransform *tilt=[NSAffineTransform transform];
    [tilt rotateByDegrees:-35]; [tilt concat];
    NSPoint tool[]={{-1.25,-6.8},{1.25,-6.8},{1,1.1},{1.35,1.4},{1.35,2.35},
        {3.1,2.35},{3.1,1.95},{5.45,1.95},{5.45,5.55},{3.1,5.55},
        {3.1,5.15},{1.55,5.15},{.85,5.75},{-2.2,5.75},{-5.8,3.55},
        {-5.6,2.7},{-2.9,3.2},{-1.35,2.3},{-1.35,1.4},{-1,1.1}};
    NSBezierPath *hammer=[NSBezierPath bezierPath];
    [hammer appendBezierPathWithPoints:tool count:sizeof(tool)/sizeof(tool[0])]; [hammer closePath];
    FFStroke(hammer,FFInk(.72),.85); [hammer fill];
    [NSGraphicsContext restoreGraphicsState];
}

/* Una sola mitad del adorno, reflejada a cada lado del título. */
static void FFScroll(CGFloat x, CGFloat y, CGFloat direction) {
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *transform=[NSAffineTransform transform];
    [transform translateXBy:x yBy:y]; [transform scaleXBy:.78*direction yBy:1]; [transform concat];
    NSBezierPath *line=[NSBezierPath bezierPath];
    [line moveToPoint:NSZeroPoint]; [line lineToPoint:NSMakePoint(43,0)];
    [line curveToPoint:NSMakePoint(68,6) controlPoint1:NSMakePoint(55,0) controlPoint2:NSMakePoint(57,12)];
    [line curveToPoint:NSMakePoint(61,4) controlPoint1:NSMakePoint(74,2) controlPoint2:NSMakePoint(64,-3)];
    [line curveToPoint:NSMakePoint(65,4) controlPoint1:NSMakePoint(60,7) controlPoint2:NSMakePoint(65,7)];
    [line moveToPoint:NSMakePoint(34,0)];
    [line curveToPoint:NSMakePoint(55,-5) controlPoint1:NSMakePoint(48,0) controlPoint2:NSMakePoint(47,-10)];
    [line curveToPoint:NSMakePoint(51,-4) controlPoint1:NSMakePoint(60,-2) controlPoint2:NSMakePoint(53,1)];
    FFStroke(line,FFSilver(.72),.7);
    [FFSilver(.88) setFill]; FFDiamond(0,0,2); FFDiamond(65,4,1.2);
    [NSGraphicsContext restoreGraphicsState];
}

static void FFDrawCard(NSRect bounds, NSUInteger rows) {
    CGFloat w=NSWidth(bounds), h=NSHeight(bounds);
    NSBezierPath *edge=[NSBezierPath bezierPath];
    NSPoint corners[]={{1,12},{1,h-12},{12,h-1},{w-12,h-1},{w-1,h-12},{w-1,12},{w-12,1},{12,1}};
    [edge appendBezierPathWithPoints:corners count:8]; [edge closePath];
    NSGradient *glass=[[NSGradient alloc] initWithColorsAndLocations:
        FFInk(.91),0.,[NSColor colorWithRed:.05 green:.108 blue:.17 alpha:.78],.21,
        FFInk(.79),.84,FFInk(.89),1.,nil];
    [glass drawInBezierPath:edge angle:-90];
    FFStroke(edge,FFInk(.85),2);
    FFStroke(edge,FFSilver(.74),.85);
    for (int side=-1;side<=1;side+=2) {
        FFScroll(NSMidX(bounds)+side*78,h-21,side);
        CGFloat x=NSMidX(bounds)+side*(w/2-5);
        [FFSilver(.28) setFill];
        NSRectFillUsingOperation(NSMakeRect(x,16,.5,h-32),NSCompositingOperationSourceOver);
        [FFSilver(.75) setFill]; FFDiamond(x,16,1.65); FFDiamond(x,h-16,1.65);
    }
    for (NSUInteger i=0;i<=rows;i++) {
        CGFloat y=h-58.5-i*32;
        BOOL end=i==0 || i==rows;
        [FFSilver(end?.54:.17) setFill];
        NSRectFillUsingOperation(NSMakeRect(14,y,w-28,end?1:.5),NSCompositingOperationSourceOver);
        if (end) {
            [FFIce(.95) setFill]; FFDiamond(w/2,y+.5,2.85);
        }
    }
}

/* Pictogramas de las once entradas de FFResourceNames en una cuadrícula de 18 pt. */
static void FFDrawResource(unsigned resource, CGFloat x, CGFloat y) {
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *transform=[NSAffineTransform transform];
    [transform translateXBy:x yBy:y]; [transform concat];
    NSColor *brass=[NSColor colorWithRed:1 green:.81 blue:.32 alpha:1];
    [brass setFill];
    NSBezierPath *glyph=[NSBezierPath bezierPath];
    glyph.lineJoinStyle=NSLineJoinStyleRound;
    switch (resource) {
        case 0: { /* Carbón */
            NSPoint p[]={{1,5},{2,13},{9,17},{15,14},{17,7},{12,1},{6,2}};
            [glyph appendBezierPathWithPoints:p count:7]; [glyph closePath]; [glyph fill];
            [FFInk(.54) setFill];
            NSPoint shade[]={{6,2},{10,7},{9,15},{14,12},{15,7},{12,2}};
            NSBezierPath *vein=[NSBezierPath bezierPath];
            [vein appendBezierPathWithPoints:shade count:6]; [vein fill]; break;
        }
        case 1: { /* Madera */
            NSPoint p[]={{9,18},{14,11},{12,11},{16,7},{13,7},{17,4},{10,4},
                {10,0},{8,0},{8,4},{1,4},{5,7},{2,7},{6,11},{4,11}};
            [glyph appendBezierPathWithPoints:p count:15]; [glyph fill]; break;
        }
        case 2: { /* Lingote */
            NSPoint p[]={{0,6},{2,10},{12,14},{16,13},{18,9},{7,4}};
            [glyph appendBezierPathWithPoints:p count:6]; [glyph fill];
            NSPoint seam[]={{2,10},{6,9},{7,4},{6,9},{16,13}};
            NSBezierPath *cut=[NSBezierPath bezierPath];
            [cut appendBezierPathWithPoints:seam count:5]; FFStroke(cut,FFInk(.8),1); break;
        }
        case 3: /* Núcleo de vapor */
            [glyph appendBezierPathWithRect:NSMakeRect(3,2,12,14)];
            [glyph appendBezierPathWithOvalInRect:NSMakeRect(5,5,8,8)];
            FFStroke(glyph,brass,1.5);
            NSRectFill(NSMakeRect(6,0,6,2)); NSRectFill(NSMakeRect(6,16,6,2)); break;
        case 4: /* Comida cruda */
            [glyph appendBezierPathWithOvalInRect:NSMakeRect(6,6,11,11)];
            [glyph appendBezierPathWithOvalInRect:NSMakeRect(1,2,3,3)];
            [glyph appendBezierPathWithOvalInRect:NSMakeRect(3,0,3,3)];
            [glyph fill]; FFStroke([NSBezierPath bezierPathWithOvalInRect:NSMakeRect(10,10,4,4)],FFInk(.8),1);
            [glyph removeAllPoints]; [glyph moveToPoint:NSMakePoint(4,3)]; [glyph lineToPoint:NSMakePoint(9,8)];
            FFStroke(glyph,brass,2.6); break;
        case 5: /* Raciones */
            [glyph appendBezierPathWithArcWithCenter:NSMakePoint(9,10) radius:8 startAngle:180 endAngle:360];
            [glyph fill]; NSRectFill(NSMakeRect(5,1,8,2));
            for (int i=5;i<=13;i+=4) {
                [glyph moveToPoint:NSMakePoint(i,12)];
                [glyph curveToPoint:NSMakePoint(i,17) controlPoint1:NSMakePoint(i+3,14) controlPoint2:NSMakePoint(i-3,15)];
            }
            FFStroke(glyph,brass,1.2); break;
        case 6: /* Perfil en I */
            NSRectFill(NSMakeRect(2,1,14,3)); NSRectFill(NSMakeRect(2,14,14,3));
            NSRectFill(NSMakeRect(7,4,4,10)); break;
        case 7: /* Placas */
            for (int i=0;i<3;i++) {
                NSPoint p[]={{1,6+4*i},{9,3+4*i},{17,6+4*i}};
                [glyph moveToPoint:p[0]]; [glyph lineToPoint:p[1]]; [glyph lineToPoint:p[2]];
            }
            FFStroke(glyph,brass,2); break;
        case 8: /* Intercambiador */
            [glyph appendBezierPathWithRoundedRect:NSMakeRect(3,2,12,14) xRadius:2 yRadius:2];
            FFStroke(glyph,brass,1.5);
            for (int i=5;i<15;i+=3) NSRectFill(NSMakeRect(1,i,16,1.5));
            break;
        case 9: /* Prótesis */
            NSRectFill(NSMakeRect(5,13,7,4)); NSRectFill(NSMakeRect(7,4,3,8));
            [glyph appendBezierPathWithOvalInRect:NSMakeRect(5.5,8,6,6)];
            [glyph fill]; NSRectFill(NSMakeRect(5,1,10,3)); break;
        case 10: /* Sepultura */
            [glyph appendBezierPathWithRoundedRect:NSMakeRect(3,2,12,14) xRadius:4 yRadius:4];
            [glyph fill]; NSRectFill(NSMakeRect(1,1,16,2));
            [FFInk(.9) setFill]; NSRectFill(NSMakeRect(8,5,2,8)); NSRectFill(NSMakeRect(6,9,6,2)); break;
    }
    [NSGraphicsContext restoreGraphicsState];
}
