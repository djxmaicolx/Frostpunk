/* Trainer UI only. Read the game's own Steam language announcement from this run. */
#import <Foundation/Foundation.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *FFTrainerLanguageFromLog(NSData *bytes)
{
    NSString *log=[[NSString alloc] initWithData:bytes encoding:NSISOLatin1StringEncoding];
    if (!log) return @"en";
    NSRegularExpression *pattern=[NSRegularExpression regularExpressionWithPattern:
        @"(?im)^(?:\\[f:[0-9]+\\] *)?Steam language:[ \\t]*([a-zA-Z0-9_-]+)(?:[ \\t(]|$)"
        options:0 error:NULL];
    NSTextCheckingResult *match=[pattern firstMatchInString:log options:0 range:NSMakeRange(0,log.length)];
    if (!match) return @"en";
    NSString *code=[log substringWithRange:[match rangeAtIndex:1]].lowercaseString;
    if ([code isEqual:@"spanish"] || [code isEqual:@"latam"] || [code isEqual:@"es"] ||
        [code hasPrefix:@"es-"] || [code hasPrefix:@"es_"]) return @"es";
    return @"en";
}

static NSString *FFTrainerLanguage(const char *run)
{
    const char *path=getenv("FF_ORIGINAL_CONSOLE_DIRECTORY");
    if (!path || !run || ![[@(path) lastPathComponent] isEqual:@(run)]) return @"en";
    int dir=open(path,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    if (dir<0) return @"en";
    struct stat s;
    int fd=-1;
    if (!fstat(dir,&s) && s.st_uid==geteuid() && (s.st_mode&0777)==0700)
        fd=openat(dir,"Game-output.log",O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC);
    close(dir);
    if (fd<0) return @"en";
    NSMutableData *data=[NSMutableData dataWithLength:256*1024];
    ssize_t count=-1;
    if (!fstat(fd,&s) && S_ISREG(s.st_mode) && s.st_uid==geteuid() && s.st_nlink==1)
        count=pread(fd,data.mutableBytes,data.length,0);
    close(fd);
    if (count<=0) return @"en";
    data.length=(NSUInteger)count;
    return FFTrainerLanguageFromLog(data);
}

static NSDictionary<NSString *,NSString *> *FFTrainerStrings;
static void FFTrainerSetLanguage(NSString *code)
{
    NSDictionary *tables=@{
        @"es":@{@"Coal":@"Carbón",@"Wood":@"Madera",@"Steel":@"Acero",@"Steam Cores":@"Núcleos de vapor",
            @"Raw Food":@"Comida cruda",@"Food Rations":@"Raciones",@"Structural Profiles":@"Perfiles estructurales",
            @"Steel Composites":@"Aleaciones de acero",@"Steam Exchangers":@"Intercambiadores de vapor",
            @"Prostheses":@"Prótesis",@"Bodies":@"Cadáveres",@"A New Home":@"Nuevo hogar",
            @"The Last Autumn":@"El último otoño",@"The Arks":@"Las arcas",@"The Refugees":@"Refugiados",
            @"The Fall of Winterhome":@"La caída de Invernia",@"On the Edge":@"Al límite",
            @"Endless Mode":@"Modo infinito",@"Frost Trainer · Materials":@"Frost Trainer · Materiales",
            @"Custom campaign":@"Personalizada",@"CITY":@"CIUDAD",@"Hope":@"Esperanza",@"Motivation":@"Motivación",
            @"Research":@"Investigación",@"Gathering":@"Recolección",
            @"Change unconfirmed.":@"Cambio sin confirmar.",
            @"Waiting for gathering to start":@"En espera de recolección",
            @"Unavailable":@"No disponible",
            @"MATERIALS":@"MATERIALES",@"Close":@"Cerrar",
            @"Resources unavailable in this city.":@"Recursos no disponibles en esta ciudad.",
            @"Change unconfirmed. Check your stock.":@"Cambio sin confirmar. Revisa las existencias."}
    };
    FFTrainerStrings=tables[code];
}
static NSString *FFText(NSString *english)
{
    return FFTrainerStrings[english] ?: english;
}
