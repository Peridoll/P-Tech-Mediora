// 自分のNUIへだけ送信する。v1/v2の接続先の違いはLua側のCore・ブリッジに任せる。
export async function postNui(route, data = {}, timeoutMs = 30000) {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const response = await fetch(`https://${GetParentResourceName()}/${route}`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json; charset=UTF-8' },
      body: JSON.stringify(data),
      signal: controller.signal,
    });
    if (!response.ok) throw new Error('通信に失敗しました。');
    const result = await response.json();
    // ブラウザが実際に結果を受け取った後にだけ完了確認を返す。処理の再送はしない。
    if (result?.requestId && result.requestStatus === 'complete') {
      fetch(`https://${GetParentResourceName()}/tabletRequestAck`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json; charset=UTF-8' },
        body: JSON.stringify({ id: result.requestId }),
      }).catch(() => {});
    }
    return result;
  } finally {
    clearTimeout(timeout);
  }
}
