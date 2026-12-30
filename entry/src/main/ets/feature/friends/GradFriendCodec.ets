/**
 * GradFriendCodec.ets — HarmonyOS 平台 HITA1 口令 GZIP + Base64URL 编解码器（与 HITA NEXT / Aura 互通）。
 */
import { util } from '@kit.ArkTS';
import { zlib } from '@kit.BasicServicesKit';
import { GradFriendProtocol, HITA1_PREFIX, SharedTimetable } from './GradFriendProtocol';

const MAX_BYTES: number = 1048576;
const MAX_TOKEN: number = 65536;

async function gzipTransform(input: Uint8Array, encode: boolean): Promise<Uint8Array> {
  const zip: zlib.Zip = zlib.createZipSync();
  const out: ArrayBuffer = new ArrayBuffer(encode ? 49152 : MAX_BYTES + 1);
  const stream: zlib.ZStream = {
    nextIn: input.buffer.slice(input.byteOffset, input.byteOffset + input.byteLength),
    availableIn: input.byteLength,
    nextOut: out,
    availableOut: out.byteLength
  };
  const initStatus: zlib.ReturnStatus = encode ?
    await zip.deflateInit2(
      stream,
      zlib.CompressLevel.COMPRESS_LEVEL_DEFAULT_COMPRESSION,
      zlib.CompressMethod.DEFLATED,
      31,
      zlib.MemLevel.MEM_LEVEL_DEFAULT,
      zlib.CompressStrategy.COMPRESS_STRATEGY_DEFAULT_STRATEGY
    ) :
    await zip.inflateInit2(stream, 31);
  if (initStatus !== zlib.ReturnStatus.OK) {
    throw new Error('口令压缩引擎初始化失败');
  }
  try {
    const status: zlib.ReturnStatus = encode ?
      await zip.deflate(stream, zlib.CompressFlushMode.FINISH) :
      await zip.inflate(stream, zlib.CompressFlushMode.FINISH);
    const state: zlib.ZStream = await zip.getZStream();
    const count: number = state.totalOut ?? 0;
    if (count >= out.byteLength) {
      throw new Error('课表口令过长，请尝试仅分享忙闲');
    }
    if (status !== zlib.ReturnStatus.STREAM_END || state.totalIn !== input.byteLength || count <= 0) {
      throw new Error('课表口令校验失败，请让好友重新分享');
    }
    return new Uint8Array(out, 0, count);
  } finally {
    if (encode) {
      await zip.deflateEnd(stream);
    } else {
      await zip.inflateEnd(stream);
    }
  }
}

function encodeBase64Url(bytes: Uint8Array): string {
  return new util.Base64Helper().encodeToStringSync(bytes)
    .replace(/\+/g, '-')
    .replace(/\//g, '_')
    .replace(/=+$/, '');
}

export class GradFriendCodec {
  static async encode(schedule: SharedTimetable): Promise<string> {
    const json: string = GradFriendProtocol.serializeWireJson(schedule);
    const bytes: Uint8Array = util.TextEncoder.create().encodeInto(json);
    if (bytes.byteLength > MAX_BYTES) {
      throw new Error('课表口令过长，请尝试仅分享忙闲');
    }
    const token: string = HITA1_PREFIX + encodeBase64Url(await gzipTransform(bytes, true));
    if (token.length > MAX_TOKEN) {
      throw new Error('课表口令过长，请尝试仅分享忙闲');
    }
    return token;
  }

  static async decode(message: string): Promise<SharedTimetable> {
    const payload: string = GradFriendProtocol.extractToken(message).slice(HITA1_PREFIX.length);
    try {
      const padded: string = payload.replace(/-/g, '+').replace(/_/g, '/') + '='.repeat((4 - payload.length % 4) % 4);
      const bytes: Uint8Array = new util.Base64Helper().decodeSync(padded);
      if (bytes.byteLength < 18 || encodeBase64Url(bytes) !== payload) {
        throw new Error('课表口令内容有误，请让好友重新分享');
      }
      const plain: Uint8Array = await gzipTransform(bytes, false);
      const json: string = util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(plain);
      return GradFriendProtocol.deserializeWireJson(json);
    } catch (e) {
      if (e instanceof Error && /[\u4e00-\u9fa5]/.test(e.message)) {
        throw e;
      }
      throw new Error('课表口令内容有误，请让好友重新分享');
    }
  }
}
