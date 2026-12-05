// Prueba de carga con k6: emite facturas válidas en 5 escalones de ritmo creciente contra la API desplegada.
// Se ejecuta con ../scripts/prueba-carga-k6.ps1, que obtiene la URL, la llave y el token y guarda el resultado.
// Los escalones 1–4 quedan bajo el plan de uso (5/s); el último lo supera a propósito para ver el 429.
import http from 'k6/http';
import exec from 'k6/execution';
import { check } from 'k6';
import { Counter } from 'k6/metrics';

const URL = __ENV.API_URL;
const JWT = __ENV.JWT;
const LLAVE = __ENV.API_KEY;
const FECHA = __ENV.FECHA; // fecha de hoy en Lima (la API rechaza fechas futuras)
const PRIMERO = Number(__ENV.PRIMER_NUMERO);

const ESCALONES = [
  { nombre: 'e1_1rps', ritmo: 1, segundos: 30 },
  { nombre: 'e2_2rps', ritmo: 2, segundos: 45 },
  { nombre: 'e3_3rps', ritmo: 3, segundos: 45 },
  { nombre: 'e4_4rps', ritmo: 4, segundos: 45 },
  { nombre: 'e5_6rps', ritmo: 6, segundos: 30 },
];

const porCodigo = new Counter('respuestas');

const scenarios = {};
const thresholds = { checks: ['rate>0.80'] };
let inicio = 0;
ESCALONES.forEach((e, i) => {
  scenarios[e.nombre] = {
    executor: 'constant-arrival-rate',
    rate: e.ritmo,
    timeUnit: '1s',
    duration: `${e.segundos}s`,
    preAllocatedVUs: 20,
    maxVUs: 40,
    startTime: `${inicio}s`,
    env: { INDICE: String(i) },
  };
  inicio += e.segundos + 5; // 5 s de pausa entre escalones para separarlos en las gráficas
  // Umbrales amplios: sirven para que el resumen traiga las métricas de cada escalón por separado
  thresholds[`http_req_duration{scenario:${e.nombre}}`] = ['p(95)<30000'];
  thresholds[`http_req_failed{scenario:${e.nombre}}`] = ['rate<=1'];
  thresholds[`http_reqs{scenario:${e.nombre}}`] = ['count>=0'];
  thresholds[`respuestas{scenario:${e.nombre},codigo:201}`] = ['count>=0'];
  thresholds[`respuestas{scenario:${e.nombre},codigo:429}`] = ['count>=0'];
  thresholds[`respuestas{scenario:${e.nombre},codigo:5xx}`] = ['count>=0'];
});

export const options = { scenarios, thresholds, summaryTrendStats: ['avg', 'min', 'med', 'p(90)', 'p(95)', 'p(99)', 'max'] };

const base = JSON.parse(open('../ejemplos/factura-valida.json'));

export default function () {
  // Número único por petición: 100 000 por escalón a partir de PRIMER_NUMERO
  const numero = PRIMERO + Number(__ENV.INDICE) * 100000 + exec.scenario.iterationInTest;
  const cuerpo = JSON.stringify({ ...base, numero, fechaEmision: FECHA });
  const r = http.post(`${URL}/comprobantes`, cuerpo, {
    headers: { 'Content-Type': 'application/json', Authorization: JWT, 'x-api-key': LLAVE },
    timeout: '60s',
  });
  const codigo = r.status >= 500 ? '5xx' : String(r.status);
  porCodigo.add(1, { codigo });
  check(r, { 'emitida (201)': (x) => x.status === 201 });
}

function valor(datos, metrica, campo) {
  const m = datos.metrics[metrica];
  return m ? m.values[campo] : 0;
}

// Resumen propio: una fila por escalón y el JSON completo para el informe
export function handleSummary(datos) {
  const filas = ESCALONES.map((e) => {
    const s = `{scenario:${e.nombre}}`;
    const total = valor(datos, `http_reqs${s}`, 'count');
    return {
      escalon: e.nombre,
      ritmo: e.ritmo,
      peticiones: total,
      rps: +(total / e.segundos).toFixed(2),
      emitidas: valor(datos, `respuestas{scenario:${e.nombre},codigo:201}`, 'count'),
      frenadas429: valor(datos, `respuestas{scenario:${e.nombre},codigo:429}`, 'count'),
      errores5xx: valor(datos, `respuestas{scenario:${e.nombre},codigo:5xx}`, 'count'),
      promedio_ms: Math.round(valor(datos, `http_req_duration${s}`, 'avg')),
      p95_ms: Math.round(valor(datos, `http_req_duration${s}`, 'p(95)')),
      p99_ms: Math.round(valor(datos, `http_req_duration${s}`, 'p(99)')),
    };
  });
  const encabezado = 'escalón   ritmo  pet.  rps   201  429  5xx  prom(ms)  p95(ms)  p99(ms)';
  const texto = [encabezado]
    .concat(
      filas.map((f) =>
        [f.escalon.padEnd(9), String(f.ritmo).padStart(5), String(f.peticiones).padStart(5), String(f.rps).padStart(5),
          String(f.emitidas).padStart(4), String(f.frenadas429).padStart(4), String(f.errores5xx).padStart(4),
          String(f.promedio_ms).padStart(9), String(f.p95_ms).padStart(8), String(f.p99_ms).padStart(8)].join(' '),
      ),
    )
    .join('\n');
  const carpeta = __ENV.SALIDA || 'resultados';
  return {
    stdout: `\n${texto}\n\n`,
    [`${carpeta}/resumen.json`]: JSON.stringify({ fecha: new Date().toISOString(), escalones: filas }, null, 2),
    [`${carpeta}/k6-completo.json`]: JSON.stringify(datos, null, 2),
  };
}
