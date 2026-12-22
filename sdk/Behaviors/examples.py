"""Regenerar los dos documentos del SDK antes de exportar con FrostEditor."""
from pathlib import Path
import json
root=Path(__file__).parent
def example(name,**values):
    (root/(name+'.json')).write_text(json.dumps(dict(api=1,version=1,**values),indent=2,ensure_ascii=False)+'\n')

example('Accumulator',component='PressureStorage',template='d3aee53d931e86bd204dab5ab7d320d1',interval=5,
        defaults=dict(pressure=0,mode='Inactivo',enabled=False,testing=False,rate=2,loss=0.2,coalCost=1,valve=40,
                      failures=0,vented=0,heat='Sin enlace térmico'),
        city=dict(installed=0),resources=dict(steam=0),
        panel=dict(title='Acumulador de vapor',
            lines=['Presión {pressure} / 100','{mode}','Carbón por ciclo {coalCost}','Vapor liberado {vented}',
                   'Vapor de la ciudad {resources.steam}','Averías {failures}','{heat}'],
            buttons=[dict(label='Encender / parar',event='toggle'),dict(label='Liberar vapor',event='release'),
                          dict(label='Ensayo sin inventario',event='test')]),
        script=(root/'Accumulator.lua').read_text(),
        nodes=[dict(id='new',op='on',event='create',next='inc',x=24,y=30),
               dict(id='inc',op='add',key='city.installed',value='1',x=240,y=30),
               dict(id='gone',op='on',event='remove',next='dec',x=24,y=160),
               dict(id='dec',op='add',key='city.installed',value='-1',x=240,y=160)])

example('Grid',component='ElectricGrid',template='$city',interval=15,resources=dict(power=0),
        defaults=dict(demand=1,cycles=0),script='',
        panel=dict(title='Red eléctrica',lines=['Electricidad {resources.power}','Ciclos {cycles}'],
                   buttons=[dict(label='Descargar',event='reset')]),
        nodes=[dict(id='clock',op='on',event='tick',next='gen',x=20,y=20),
               dict(id='gen',op='add',key='resources.power',value='dt / 5 - e.demand',next='count',x=240,y=20),
               dict(id='count',op='add',key='cycles',value='1',next='test',x=460,y=20),
               dict(id='test',op='if',value='resources.power >= 10',next='notice',x=680,y=20),
               dict(id='notice',op='notify',value='"Excedente de electricidad"',x=900,y=20),
               dict(id='reset',op='on',event='reset',next='empty',x=20,y=190),
               dict(id='empty',op='set',key='resources.power',value='0',x=240,y=190),
               dict(id='steam',op='on',event='message:steam',next='turbine',x=20,y=360),
               dict(id='turbine',op='add',key='resources.power',value='data.data.units / 4',x=240,y=360)])
