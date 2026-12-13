#ifndef FF_INPUT_OWNERSHIP_H
#define FF_INPUT_OWNERSHIP_H
#include <stdbool.h>
#include <stdint.h>
typedef struct { uint8_t keys[256]; uint32_t buttons; } FFInputOwnership;
 
static bool FFOwnKey(FFInputOwnership *s,unsigned key,bool down,bool repeat,bool panel)
{
    if (key>=256) return false;
    if (down) {
        if (!s->keys[key]) s->keys[key]=(panel && !repeat) ? 2 : 1;
        return s->keys[key]==2;
    }
    bool own=s->keys[key]==2; s->keys[key]=0; return own;
}
static bool FFOwnMouse(FFInputOwnership *s,unsigned button,bool down,bool up,bool inside)
{
    if (button>=32) return false;
    uint32_t bit=UINT32_C(1)<<button;
    if (down && inside) s->buttons|=bit;
    bool own=(s->buttons&bit)!=0;
    if (up) s->buttons&=~bit;
    return own;
}
#endif
