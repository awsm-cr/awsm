// The part of compare.cr that runs V8, for d8. See run.cr. Arguments: the directory and the
// names of the modules in it.
const THREADS = 4;

function result(call) {
  try {
    let values = call();
    if (values === undefined) values = [];
    if (!Array.isArray(values)) values = [values];
    return values.map((v) => (typeof v === 'bigint' ? BigInt.asUintN(64, v) : v >>> 0).toString()).join(' ');
  } catch (error) {
    if (!(error instanceof WebAssembly.RuntimeError)) throw error;
    return 'trap: ' + error.message;
  }
}

// Its instance is not that of others, but the object is.
function thread() {
  onmessage = ({data: {bytes, object, number}}) => {
    const {run} = new WebAssembly.Instance(new WebAssembly.Module(bytes)).exports;
    postMessage((run(object, number) >>> 0).toString());
  };
}

const [directory, ...names] = arguments;
for (const name of names) {
  const bytes = readbuffer(`${directory}/${name}.wasm`);
  const {exports} = new WebAssembly.Instance(new WebAssembly.Module(bytes));
  if (name.endsWith('.threads')) {
    const object = exports.make();
    const workers = Array.from({length: THREADS}, () => new Worker(thread, {type: 'function'}));
    workers.forEach((worker, number) => worker.postMessage({bytes, object, number}));
    print(`${name}\tv8\trun\t${workers.map((worker) => worker.getMessage()).join(' ')}`);
    print(`${name}\tv8\tcheck\t${result(() => exports.check(object))}`);
    workers.forEach((worker) => worker.terminate());
    continue;
  }
  for (const [key, value] of Object.entries(exports)) print(`${name}\tv8\t${key}\t${result(value)}`);
}
