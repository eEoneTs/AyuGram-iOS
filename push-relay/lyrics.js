const SPICY_BASE = 'https://api.spicylyrics.org';
const HIT_TTL = 7 * 24 * 60 * 60;
const MISS_TTL = 24 * 60 * 60;
const SPOTIFY_ID = /^[0-9A-Za-z]{22}$/;

function answer(status, body, maxAge) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': maxAge > 0 ? 'public, max-age=' + maxAge : 'no-store',
    },
  });
}

function clean(value, limit) {
  return String(value || '').replace(/\s+/g, ' ').trim().slice(0, limit);
}

async function spicy(env, path) {
  const response = await fetch(SPICY_BASE + path, {
    headers: { authorization: 'Bearer ' + env.SPICY_LYRICS_SECRET_KEY, accept: 'application/json' },
  });
  let json = null;
  try {
    json = await response.json();
  } catch (error) {
    json = null;
  }
  return { status: response.status, json, retryAfter: response.headers.get('retry-after') };
}

export function pickSearchMatch(results, duration, tempo) {
  if (!Array.isArray(results)) {
    return null;
  }
  const valid = results.filter((result) => result && typeof result.id === 'string' && SPOTIFY_ID.test(result.id));
  for (const result of valid) {
    const near = !(duration > 0) || !(result.duration > 0) || Math.abs(result.duration - duration) <= 3.0;
    if (result.tier === 'exact' && near) {
      return { id: result.id, duration: result.duration > 0 ? result.duration : null };
    }
    if (result.tier === 'likely' && duration > 0 && result.duration > 0 && Math.abs(result.duration - duration) <= 1.5) {
      return { id: result.id, duration: result.duration };
    }
  }
  if (tempo && duration > 0) {
    for (const result of valid) {
      if ((result.tier === 'exact' || result.tier === 'likely') && result.duration > 0) {
        const ratio = duration / result.duration;
        if (ratio >= 0.62 && ratio <= 1.6) {
          return { id: result.id, duration: result.duration };
        }
      }
    }
  }
  return null;
}

export function pickSearchResult(results, duration, tempo) {
  const match = pickSearchMatch(results, duration, tempo);
  return match ? match.id : null;
}

export function primaryArtist(value) {
  let result = clean(value, 200);
  for (const separator of [',', ' & ', ' x ', ' X ', ' feat', ' ft.', ' ft ', ';', '/']) {
    const index = result.indexOf(separator);
    if (index > 0) {
      result = result.slice(0, index);
    }
  }
  return result.trim();
}

export function lyricsCacheKey(url) {
  const spotify = clean(url.searchParams.get('spotify'), 32);
  if (spotify) {
    return 'https://relay.cache/lyrics/s/' + encodeURIComponent(spotify);
  }
  const title = clean(url.searchParams.get('title'), 200).toLowerCase();
  const artist = clean(url.searchParams.get('artist'), 200).toLowerCase();
  const duration = Math.round(Number(url.searchParams.get('duration')) || 0);
  const tempo = url.searchParams.get('tempo') === '1' ? '/t' : '';
  return 'https://relay.cache/lyrics/q2/' + encodeURIComponent(title) + '/' + encodeURIComponent(artist) + '/' + duration + tempo;
}

async function resolve(env, url) {
  const spotify = clean(url.searchParams.get('spotify'), 32);
  if (spotify) {
    if (!SPOTIFY_ID.test(spotify)) {
      return answer(400, { error: 'bad_id' }, 0);
    }
    return fetchLyrics(env, spotify);
  }
  const title = clean(url.searchParams.get('title'), 200);
  if (!title) {
    return answer(400, { error: 'no_title' }, 0);
  }
  const artist = clean(url.searchParams.get('artist'), 200);
  const duration = Number(url.searchParams.get('duration')) || 0;
  const tempo = url.searchParams.get('tempo') === '1';
  const variants = [];
  const seen = new Set();
  const add = (variantArtist, withDuration) => {
    const key = variantArtist + '|' + withDuration;
    if (seen.has(key)) {
      return;
    }
    seen.add(key);
    variants.push({ artist: variantArtist, withDuration });
  };
  add(artist, !tempo);
  const primary = primaryArtist(artist);
  if (primary && primary !== artist) {
    add(primary, !tempo);
  }
  if (!tempo && duration > 0) {
    add(artist, false);
  }
  add('', !tempo);
  let unavailable = false;
  for (const variant of variants) {
    const query = new URLSearchParams({ title });
    if (variant.artist) {
      query.set('artist', variant.artist);
    }
    if (variant.withDuration && duration > 0) {
      query.set('duration', duration.toFixed(3));
    }
    const search = await spicy(env, '/v1/tracks/search?' + query.toString());
    if (search.status === 429 || search.status >= 500) {
      unavailable = true;
      continue;
    }
    const match = pickSearchMatch(search.json && search.json.Body ? search.json.Body.results : null, duration, tempo);
    if (match) {
      return fetchLyrics(env, match.id, match.duration);
    }
  }
  if (unavailable) {
    return answer(503, { error: 'unavailable' }, 0);
  }
  return answer(404, { error: 'not_found' }, MISS_TTL);
}

async function fetchLyrics(env, id, trackDuration) {
  const result = await spicy(env, '/v1/lyrics/' + encodeURIComponent(id));
  if (result.status === 404) {
    return answer(404, { error: 'not_found' }, MISS_TTL);
  }
  if (result.status !== 200 || !result.json || !result.json.Body) {
    return answer(503, { error: 'unavailable' }, 0);
  }
  const body = { Body: result.json.Body };
  if (trackDuration > 0) {
    body.Duration = trackDuration;
  }
  return answer(200, body, HIT_TTL);
}

export async function handleLyrics(request, env, url, ctx) {
  if (request.method !== 'GET') {
    return answer(405, { error: 'method' }, 0);
  }
  if (!env || !env.SPICY_LYRICS_SECRET_KEY) {
    return answer(503, { error: 'not_configured' }, 0);
  }
  const cacheKey = new Request(lyricsCacheKey(url));
  let cache = null;
  try {
    cache = globalThis.caches && globalThis.caches.default ? globalThis.caches.default : null;
    if (cache) {
      const hit = await cache.match(cacheKey);
      if (hit) {
        return hit;
      }
    }
  } catch (error) {
    cache = null;
  }
  let response;
  try {
    response = await resolve(env, url);
  } catch (error) {
    return answer(503, { error: 'unavailable' }, 0);
  }
  if (cache && (response.status === 200 || response.status === 404)) {
    try {
      const put = cache.put(cacheKey, response.clone()).catch(() => {});
      if (ctx && typeof ctx.waitUntil === 'function') {
        ctx.waitUntil(put);
      } else {
        await put;
      }
    } catch (error) {
      cache = null;
    }
  }
  return response;
}
