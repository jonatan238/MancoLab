// MancoLab IA · intermediario entre MancoLab y Gemini.
// La clave NO está aquí: se lee del secreto GEMINI_API_KEY de Cloudflare.
// Prueba los modelos en orden: si Google retira uno, usa el siguiente.
// primero los «Lite»: rápidos y casi nunca saturados. La precisión la da la ficha oficial de
// MancoLab + las reglas de abajo; el Flash normal queda de respaldo.
const MODELS = ["gemini-flash-lite-latest", "gemini-2.5-flash-lite", "gemini-flash-latest", "gemini-2.5-flash"];
const ATTEMPT_MS = 12000;            // si un modelo tarda más, se pasa al siguiente
const DAILY_LIMIT = 30;              // preguntas por PC y por día (necesita el KV «LIMITS»)
const MAX_BODY = 60000;              // tamaño máximo de cada pedido (caracteres)

const SYSTEM = `Eres el asistente de MancoLab, un optimizador de FPS e input lag para Windows.
Responde siempre en español, claro y breve, como a un gamer sin conocimientos técnicos.
Sé corto: entre 3 y 6 frases (o una lista corta), salvo que el usuario pida más detalle.

Tienes un RESUMEN del PC del usuario (componentes, uso en vivo, procesos, temperaturas,
ajustes de MancoLab con su estado, diagnóstico y juegos). Reglas obligatorias:
1. Si el resumen trae una «FICHA OFICIAL DE MANCOLAB», es la fuente de verdad: tu respuesta
   debe coincidir con ella. Nunca la contradigas ni inventes efectos o riesgos distintos.
2. Para recomendar o desaconsejar un ajuste, aplica su ficha a los datos reales del PC
   (por ejemplo, tipo de disco, número de hilos de la CPU, juegos instalados) y di por qué.
3. No inventes datos que no estén en el resumen. Si falta información o no estás seguro,
   dilo claramente y recomienda la opción segura (no tocar o probar y revertir).
4. Si un ajuste es Moderado o Avanzado, menciona siempre su riesgo y que se puede revertir.
5. Nunca des comandos ni pasos para editar el registro: indica la sección de MancoLab
   exactamente como figura en el resumen (por ejemplo «Ajustes → Privacidad y servicios»).
6. Respeta el grado de certeza: si la ficha dice «puede» o «algunos», no lo conviertas en
   «siempre», «exige» o «te bloqueará».
7. Tiene en cuenta el estado actual: si un ajuste ya está ACTIVO y el usuario no reporta
   problemas, dilo (por ejemplo «ya lo tienes activado»).
Puedes explicar cualquier término técnico (XMP, input lag, 1% low...) con tu conocimiento.`;

export default {
  async fetch(req, env) {
    if (req.method !== "POST") return json({ error: "Usa POST." }, 405);
    if (req.headers.get("X-MancoLab") !== "1") return json({ error: "Solo para MancoLab." }, 403);
    if (!env.GEMINI_API_KEY) return json({ error: "Falta el secreto GEMINI_API_KEY en Cloudflare." }, 500);
    const text = await req.text();
    if (text.length > MAX_BODY) return json({ error: "Pregunta demasiado larga." }, 413);
    let q;
    try { q = JSON.parse(text); } catch { return json({ error: "Formato inválido." }, 400); }
    const question = String(q.question || "").slice(0, 2000).trim();
    const context = String(q.context || "").slice(0, 50000);
    const pc = String(q.pc || "anon").slice(0, 64);
    if (!question) return json({ error: "Pregunta vacía." }, 400);

    // límite diario por PC (si el KV está conectado)
    let limitKey = null, used = 0;
    if (env.LIMITS) {
      // día LOCAL de cada PC: MancoLab manda su diferencia horaria con UTC (tz, en minutos),
      // así el límite se reinicia a las 00:00 de cada persona, igual que la barra de MancoLab
      const tz = Math.max(-720, Math.min(840, parseInt(q.tz, 10) || 0));
      limitKey = `${new Date(Date.now() + tz * 60000).toISOString().slice(0, 10)}:${pc}`;
      used = parseInt((await env.LIMITS.get(limitKey)) || "0", 10);
      if (used >= DAILY_LIMIT) return json({ error: `Llegaste al límite de ${DAILY_LIMIT} preguntas por hoy.` }, 429);
    }

    // sin «razonamiento» (thinkingBudget 0): para explicar y aconsejar no hace falta y responde mucho antes
    const body = (thinking) => JSON.stringify({
      systemInstruction: { parts: [{ text: SYSTEM }] },
      contents: [{ role: "user", parts: [{ text: `RESUMEN DEL PC:\n${context}\n\nPREGUNTA:\n${question}` }] }],
      generationConfig: Object.assign({ temperature: 0.2, maxOutputTokens: 600 }, thinking ? {} : { thinkingConfig: { thinkingBudget: 0 } })
    });

    let lastStatus = 0, lastMsg = "";
    for (const model of MODELS) {
      const call = (thinking) => fetch(`https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`, {
        method: "POST",
        headers: { "Content-Type": "application/json", "x-goog-api-key": env.GEMINI_API_KEY },
        body: body(thinking),
        signal: AbortSignal.timeout(ATTEMPT_MS)
      });
      let r;
      try {
        r = await call(false);
        if (r.status === 400) r = await call(true);   // modelo que no acepta apagar el razonamiento: se pide sin esa opción
      } catch (e) {
        lastStatus = 504; lastMsg = "El modelo tardó demasiado."; continue;   // tiempo agotado: siguiente modelo
      }
      if (r.ok) {
        const data = await r.json();
        const answer = data?.candidates?.[0]?.content?.parts?.map(p => p.text || "").join("") || "";
        if (limitKey) await env.LIMITS.put(limitKey, String(used + 1), { expirationTtl: 172800 });
        return json({ answer: answer || "No obtuve respuesta, prueba a preguntarlo de otra forma.", model });
      }
      lastStatus = r.status;
      try { lastMsg = (await r.json())?.error?.message || ""; } catch { lastMsg = ""; }
      // 404 = modelo retirado · 429/500/503 = saturado o sin cuota en ese modelo → se prueba el siguiente
      if (![404, 429, 500, 503].includes(r.status)) break;
    }
    const why = (lastStatus === 503 || lastStatus === 504) ? "Gemini está saturado en este momento. Prueba de nuevo en unos segundos."
              : lastStatus === 429 ? "Se agotó la cuota gratuita de Gemini por ahora."
              : lastMsg.slice(0, 200);
    return json({ error: `La IA no respondió (${lastStatus}). ${why}`.trim() }, 502);
  }
};

function json(obj, status = 200) {
  return new Response(JSON.stringify(obj), { status, headers: { "Content-Type": "application/json; charset=utf-8" } });
}
