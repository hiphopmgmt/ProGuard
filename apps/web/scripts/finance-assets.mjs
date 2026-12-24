import {mkdirSync,copyFileSync,readdirSync} from 'node:fs';import {resolve,dirname} from 'node:path';import {createRequire} from 'node:module';const require=createRequire(import.meta.url);const base=resolve('public/finance-assets');mkdirSync(resolve(base,'core'),{recursive:true});const root=dirname(require.resolve('tesseract.js/package.json'));copyFileSync(resolve(root,'dist/worker.min.js'),resolve(base,'worker.min.js'));const core=dirname(require.resolve('tesseract.js-core/package.json'));for(const f of readdirSync(core)){if(/^tesseract-core.*\.(wasm|js)$/.test(f))copyFileSync(resolve(core,f),resolve(base,'core',f))}const pdf=dirname(require.resolve('pdfjs-dist/package.json'));copyFileSync(resolve(pdf,'build/pdf.worker.min.mjs'),resolve(base,'pdf.worker.min.mjs'));
for (const language of ['por', 'eng']) {
 const data = dirname(require.resolve('@tesseract.js-data/' + language + '/package.json'));
 const filename = language + '.traineddata.gz';
 copyFileSync(resolve(data, '4.0.0_best_int', filename), resolve(base, filename));
}
