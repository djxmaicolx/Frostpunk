const assert=require('node:assert/strict');
const path=require('node:path');
const catalog=JSON.parse(require('node:child_process').execFileSync('python3',['-B',
  path.resolve(__dirname,'Readers/catalog_export.py')]));
const model=require('./project.js')(catalog),pack=require('./package.js');
const key='6373a47b5aae7aad2d40767fbe2a88e2.construction.';
const wood=new Map([[key+'wood',5]]),hours=new Map([[key+'hours',0.75]]);
const mods=new Map([['wood',wood],['hours',hours]]);
hours.requires='wood@1.0.0';
wood.requires='hours@1.0.0';
assert.throws(()=>model.write(mods),/circular/);
delete wood.requires;
hours.requires='wood@1.0.1';
assert.throws(()=>model.write(mods),/necesita/);
wood.release='1.0.1';
const saved=model.write(mods);
assert.equal(model.write(model.read(saved)),saved);
pack(model,mods).then(async({blob})=>process.stdout.write(Buffer.from(await blob.arrayBuffer())));
