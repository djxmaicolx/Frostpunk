#ifndef FF_BEHAVIOR_H
#define FF_BEHAVIOR_H
 

void *FFBehaviorOpen(const char *planJSON);
const char *FFBehaviorStep(void *vm, const char *inputJSON);
void FFBehaviorClose(void *vm);
#endif
