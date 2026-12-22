import base64

import math

from map_export import spatial, scenes, check

def project(camera, point):
    angle, scale, sine, cy, focal = camera
    a = math.radians(angle)
    c = math.sqrt(1-sine*sine)
    x, y, z = point
    u, d = x*math.cos(a)+z*math.sin(a), x*math.sin(a)-z*math.cos(a)
    w = 1-scale*(c*d+sine*y)/focal
    return 756+scale*u/w, 491+(cy-491+scale*(sine*d-c*y))/w

def packed(data):
    return base64.b64encode(data).decode('ascii')
