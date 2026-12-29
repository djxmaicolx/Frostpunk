#pragma once

// El mod de la campaña guarda la motivación como entero desde el regreso.
// Leer y ejecutar por las mismas funciones que el diario. Algunos símbolos
// son locales: exigir siempre la firma del código antes de tomar la dirección.
enum { FFWSet, FFWRelease, FFWLookup, FFWInteger, FFWEvent, FFWInit, FFWInvoke, FFWDestroy };
static const struct { uintptr_t address; size_t length; const char *sha; } FFWCalls[]={
    {0x10127b80c,96,"6b4910019b0318c36438fb1fb3ee43cb154b7a10bb20068700d777e760035252"},
    {0x10127b2f0,64,"66ce4b964407aa7e0af2bbf8b47db70fb7a5c853085074117b9e8bcb3383d969"},
    {0x1007637b6,64,"4381e5e00bb5c067462281e2a4cb6cccfccbd623489d0b7a3e4b90ae0e2fb9d1"},
    {0x100099dcc,64,"e1b823bc159413b0ce769d5e10d5252585fdd62a4e8d32adf9da362f742529cc"},
    {0x100082d0c,64,"c7c91e0e03178d28007c3acfebab489ef04c27be6bf89caf44139199251e1507"},
    {0x1000dfe90,128,"3033788f158d937ddf1639d6b5ca216ac2e1d09d54a35b88bedeb7c2df4184e2"},
    {0x10054604a,524,"bc69c3763c95d16ffc5bd2118854127ef7e14e2d0d069517e69505cb173f6aac"},
    {0x10005d360,48,"7b7b457579b12efa6b44e57f2a1006f4ccbb91de0febd59f88d17cca302f0d96"},
};
static bool FFWCheck(unsigned begin,unsigned end)
{
    for (unsigned i=begin;i<=end;i++)
        if (!host->verifyCode(FFWCalls[i].address,FFWCalls[i].length,FFWCalls[i].sha)) return false;
    return true;
}
static uintptr_t FFWAddress(unsigned i)
{
    return FFMenuAddress(FFWCalls[i].address,host->slide);
}
static bool FFWRead(uintptr_t executor,const char *name,int32_t *value)
{
    typedef void (*Set)(uintptr_t *,const char *);
    typedef uintptr_t (*Lookup)(uintptr_t,const uintptr_t *);
    typedef uintptr_t (*Integer)(void);
    typedef void (*Release)(uintptr_t *);
    uintptr_t key=0,type=0;
    ((Set)FFWAddress(FFWSet))(&key,name);
    uintptr_t entry=((Lookup)FFWAddress(FFWLookup))(executor,&key);
    bool ok=entry && entry<=UINTPTR_MAX-12 && host->read(entry,&type,8) && type &&
        type==((Integer)FFWAddress(FFWInteger))() && host->read(entry+8,value,4);
    ((Release)FFWAddress(FFWRelease))(&key);
    return ok;
}
static bool FFWIdentity(uintptr_t entry,const uint8_t expected[16])
{
    uint8_t actual[16];
    return entry && entry<=UINTPTR_MAX-24 && host->read(entry+8,actual,16) && !memcmp(actual,expected,16);
}
// -1 conserva el comportamiento normal. -2 bloquea ambas acciones si la
// separación puede estar activa y no hay lectura fiable de la ciudad.
static int FFWinterValue(const FFTrainerSnapshot *city)
{
    static const uint8_t scenario[]={0x69,0x7c,0x2a,0x05,0xd8,0x91,0x5f,0xbb,0xac,0xe7,0x54,0xae,0x52,0x5c,0x5d,0x6b};
    uintptr_t clock=0,executor=0;
    int64_t now=0;
    int32_t ready=0,value=0;
    if (strcasecmp(city->scenarioName,"SITE113_WHATIF") || !FFWIdentity(city->scenario,scenario)) return -1;
    if (!NSThread.isMainThread || host->guard(NO) ||
        !FFSystem(0x102dbf120,0x101816c98,0x101816db8,&clock) || !host->read(clock+0xb0,&now,8)) return -2;
    if (now<56693568307200LL) return -1;
    if (!FFSystem(0x102dc1838,0x101861590,0x1018616b0,&executor) || !FFWCheck(FFWSet,FFWInteger)) return -2;
    if (!FFWRead(executor,"Site113MotivationReady",&ready) || !ready) return -1;
    return ready==1 && FFWRead(executor,"Site113Motivation",&value) && value>=0 && value<=100 ? value : -2;
}
static bool FFWIncrease(const FFTrainerSnapshot *city,int delta)
{
    // Eventos manuales de winter_morale.py. Nunca escribir directamente la
    // tabla de variables ni aplicar puntos a Esperanza si falta un evento.
    static const uint8_t events[][16]={
        {0x45,0x84,0x74,0x95,0x31,0x32,0x53,0xc5,0xa4,0x72,0x50,0xd3,0x71,0x88,0xe3,0x00},
        {0xdd,0xa3,0x8a,0x18,0xa4,0x07,0x5a,0x3c,0xb4,0x04,0x17,0xf3,0x3b,0x81,0x89,0x08},
    };
    typedef uintptr_t (*Resolve)(const uint8_t *);
    typedef void (*Init)(void *,uintptr_t,void *);
    typedef void (*Invoke)(uintptr_t,uintptr_t,const void *,bool);
    typedef void (*Release)(void *);
    uintptr_t system=0;
    if ((delta!=5 && delta!=10) || !NSThread.isMainThread || !host->inCity() || host->guard(YES)) return false;
    int before=FFWinterValue(city);
    if (before<0 || before>=100 || !FFWCheck(FFWEvent,FFWDestroy) ||
        !FFSystem(0x102dbf178,0x101817688,0x1018177e8,&system)) return false;
    const uint8_t *guid=events[delta==10];
    uintptr_t entry=((Resolve)FFWAddress(FFWEvent))(guid);
    if (!FFWIdentity(entry,guid)) return false;
    _Alignas(16) uint8_t context[64]={0};
    ((Init)FFWAddress(FFWInit))(context,0,NULL);
    ((Invoke)FFWAddress(FFWInvoke))(system,entry,context,true);
    ((Release)FFWAddress(FFWDestroy))(context);
    return FFWinterValue(city)==MIN(100,before+delta);
}
