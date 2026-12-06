import { SANCTUARY_UPLOAD_LIMIT } from "./sanctuary-publication.js";

const CHUNK_BYTES = 384 * 1024;
const MAX_UPLOADS = 4;
const EXPIRES = 5 * 60 * 1000;
const uploads = new Map();
export const SANCTUARY_CHUNK_LIMIT = CHUNK_BYTES * 4 / 3 + 512;

export function receiveSanctuaryChunk(accountId, request, now = Date.now()) {
  const { id, size, offset, data } = request ?? {};
  if (typeof id !== "string" || !/^[a-f0-9-]{36}$/.test(id) ||
      !Number.isInteger(size) || size < 1 || size > SANCTUARY_UPLOAD_LIMIT ||
      !Number.isInteger(offset) || offset < 0 || offset >= size ||
      typeof data !== "string" || data.length > CHUNK_BYTES * 4 / 3 ||
      data.length % 4 !== 0 || !/^[A-Za-z0-9+/]+={0,2}$/.test(data))
    return { error: "invalid_sanctuary_chunk" };
  const bytes = Buffer.from(data, "base64");
  if (bytes.length !== Math.min(CHUNK_BYTES, size - offset))
    return { error: "invalid_sanctuary_chunk" };

  for (const [account, upload] of uploads)
    if (upload.expires <= now) uploads.delete(account);
  if (offset === 0) {
    if (!uploads.has(accountId) && uploads.size >= MAX_UPLOADS)
      return { error: "sanctuary_upload_busy" };
    uploads.set(accountId, { id, size, offset: 0, chunks: [], expires: now + EXPIRES });
  }
  const upload = uploads.get(accountId);
  if (!upload || upload.id !== id || upload.size !== size || upload.offset !== offset)
    return { error: "sanctuary_upload_interrupted" };

  upload.chunks.push(bytes);
  upload.offset += bytes.length;
  upload.expires = now + EXPIRES;
  if (upload.offset < size) return { offset: upload.offset };

  uploads.delete(accountId);
  try {
    return { map: JSON.parse(Buffer.concat(upload.chunks, size).toString("utf8")) };
  } catch {
    return { error: "invalid_sanctuary_map" };
  }
}
