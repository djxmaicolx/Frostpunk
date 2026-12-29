#pragma once
#include <stdbool.h>
#include <stdint.h>

// HUD de 1280 × 720, centro de Ajustes y paso vertical de la columna.
enum { FFGearX=21, FFGearY=19, FFHammerStep=27, FFHammerY=FFGearY+FFHammerStep };
enum { FFResourceCount = 11, FFStep = 50, FFMaximumAmount = 1000000 };
static const char *FFResourceNames[FFResourceCount] = {
    "Coal", "Wood", "Steel", "Steam Cores", "Raw Food", "Food Rations",
    "Wooden Materials", "Steel Plates", "Steam Tools", "Augmentation parts", "Bodies"
};
typedef struct {
    uintptr_t state, economy, entries;
    int32_t count;
    uintptr_t resource[FFResourceCount];
    int32_t amount[FFResourceCount], capacity[FFResourceCount];
    uintptr_t scenario, layout;
    char scenarioName[64];
} FFTrainerSnapshot;

static inline bool FFTrainerTarget(int32_t current,int32_t delta,int32_t *target)
{
    if (current<0 || (delta!=FFStep && delta!=-FFStep)) return false;
    int64_t result=(int64_t)current+delta;
    if (result<0 || result>FFMaximumAmount) return false;
    *target=(int32_t)result;
    return true;
}

/* El contrato de 50 de FrostMultiplayer se mantiene independiente. */
static inline bool FFSmallSteps(unsigned i) { return i==3 || (i>=6 && i<=8); }
static inline bool FFMaterialTarget(const FFTrainerSnapshot *city,unsigned i,int32_t delta,int32_t *target)
{
    if (i>=FFResourceCount || !city->resource[i] || city->amount[i]<0) return false;
    if (FFSmallSteps(i) ? (delta!=1 && delta!=5) : (delta!=-50 && delta!=50 && delta!=100)) return false;
    int64_t result=(int64_t)city->amount[i]+delta;
    if (result<0 || result>FFMaximumAmount ||
        (delta>0 && city->capacity[i]>0 && result>city->capacity[i])) return false;
    *target=(int32_t)result;
    return true;
}

/* Dos fracciones exactas distinguen nuestro ritmo de un modificador ajeno. */
static const float FFBonus[2]={1.3125f,1.6875f};
