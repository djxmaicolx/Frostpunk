ZERO = '0'*32

def objects(obj, parent=None, field=None, slot=None):
    if isinstance(obj,dict) and '$type' in obj:
        yield obj,parent,field,slot
        for key,x in obj.items():
            yield from objects(x,obj,key)
    elif isinstance(obj,list):
        for i,x in enumerate(obj):
            yield from objects(x,parent,field,i)
