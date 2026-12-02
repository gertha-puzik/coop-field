using System;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Net.WebSockets;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using Newtonsoft.Json.Linq;

namespace Elysia.UnityTrial
{
    public sealed class RoomClient : IDisposable
    {
        private const int MaxFrame = 16 * 1024 * 1024;
        private const int MaxImage = 4 * 1024 * 1024;
        private readonly HttpClient http;
        private readonly CancellationTokenSource lifetime;
        private readonly CancellationToken cancellation;
        private readonly SemaphoreSlim sending = new SemaphoreSlim(1);
        private readonly ClientWebSocket socket;
        private bool disposed;
        private readonly Uri origin;

        public RoomClient(string address)
        {
            if (!Uri.TryCreate(address.Trim(), UriKind.Absolute, out var parsed) ||
                !(parsed.Scheme == "https" || parsed.Scheme == "http" && parsed.IsLoopback) ||
                parsed.UserInfo.Length != 0 || parsed.AbsolutePath != "/" ||
                parsed.Query.Length != 0 || parsed.Fragment.Length != 0)
                throw new ArgumentException("Укажите HTTPS-адрес или локальный HTTP.");
            origin = parsed;
            http = new HttpClient(new HttpClientHandler
            {
                AllowAutoRedirect = false,
                UseCookies = false
            }) { Timeout = TimeSpan.FromSeconds(12) };
            socket = new ClientWebSocket();
            lifetime = new CancellationTokenSource();
            cancellation = lifetime.Token;
        }

        public async Task Connect(string login, string password)
        {
            var body = new JObject { ["login"] = login, ["pass"] = password }.ToString();
            using var content = new StringContent(body, Encoding.UTF8, "application/json");
            using var reply = await http.PostAsync(new Uri(origin, "/auth/login"), content, cancellation);
            if (reply.StatusCode == HttpStatusCode.Unauthorized)
                throw new InvalidOperationException("Логин или пароль не подошли.");
            if ((int)reply.StatusCode == 429)
                throw new InvalidOperationException("Подождите перед следующей попыткой входа.");
            reply.EnsureSuccessStatusCode();
            var cookie = reply.Headers.TryGetValues("Set-Cookie", out var headers)
                ? headers.Select(header => header.Split(';')[0].Trim())
                    .FirstOrDefault(pair => Regex.IsMatch(pair, "^coop_session=[0-9a-f]+$"))
                : null;
            if (cookie == null)
                throw new InvalidOperationException("Сервер не выдал игровую сессию.");

            socket.Options.SetRequestHeader("Cookie", cookie);
            var endpoint = new UriBuilder(origin) { Scheme = origin.Scheme == "https" ? "wss" : "ws", Path = "/ws" };
            using var handshake = CancellationTokenSource.CreateLinkedTokenSource(cancellation);
            handshake.CancelAfter(TimeSpan.FromSeconds(12));
            await socket.ConnectAsync(endpoint.Uri, handshake.Token);
            await Send("join", new JObject { ["room"] = "test", ["resume"] = true });
        }

        public async Task Send(string name, JObject payload)
        {
            await sending.WaitAsync(cancellation);
            try
            {
                if (socket.State != WebSocketState.Open)
                    return;
                var bytes = Encoding.UTF8.GetBytes(new JArray(name, payload).ToString(Newtonsoft.Json.Formatting.None));
                await socket.SendAsync(new ArraySegment<byte>(bytes), WebSocketMessageType.Text, true, cancellation);
            }
            finally
            {
                sending.Release();
            }
        }

        public async Task Listen(Action<string, JToken> receive)
        {
            var buffer = new byte[16384];
            using var frame = new MemoryStream();
            while (socket.State == WebSocketState.Open)
            {
                frame.SetLength(0);
                WebSocketReceiveResult part;
                do
                {
                    part = await socket.ReceiveAsync(new ArraySegment<byte>(buffer), cancellation);
                    if (part.MessageType == WebSocketMessageType.Close)
                        return;
                    if (frame.Length + part.Count > MaxFrame)
                        throw new IOException("Слишком большой снимок комнаты.");
                    frame.Write(buffer, 0, part.Count);
                } while (!part.EndOfMessage);
                if (part.MessageType == WebSocketMessageType.Text &&
                    JToken.Parse(Encoding.UTF8.GetString(frame.GetBuffer(), 0, (int)frame.Length)) is JArray packet &&
                    packet.Count == 2 && packet[0].Type == JTokenType.String)
                    receive(packet[0].Value<string>(), packet[1]);
            }
        }

        public async Task<byte[]> LoadSprite(string id)
        {
            if (!Regex.IsMatch(id ?? "", "^[a-z0-9-]{1,64}$"))
                return null;
            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellation);
            timeout.CancelAfter(TimeSpan.FromSeconds(12));
            var deadline = timeout.Token;
            // A static site can answer 200 with HTML on the first path.
            foreach (var prefix in new[] { "/sprites/", "/sprites/file/" })
            {
                using var reply = await http.GetAsync(new Uri(origin, prefix + id + ".png"),
                    HttpCompletionOption.ResponseHeadersRead, deadline);
                if (!reply.IsSuccessStatusCode || reply.Content.Headers.ContentLength > MaxImage)
                    continue;
                using var stream = await reply.Content.ReadAsStreamAsync();
                var buffer = new byte[8192];
                using var image = new MemoryStream();
                int count;
                while ((count = await stream.ReadAsync(buffer, 0, buffer.Length, deadline)) != 0 &&
                       image.Length + count <= MaxImage)
                    image.Write(buffer, 0, count);
                if (count == 0 && image.Length >= 8)
                {
                    var bytes = image.ToArray();
                    if (bytes[0] == 137 && bytes[1] == 80 && bytes[2] == 78 && bytes[3] == 71 &&
                        bytes[4] == 13 && bytes[5] == 10 && bytes[6] == 26 && bytes[7] == 10)
                        return bytes;
                }
            }
            return null;
        }

        public void Dispose()
        {
            if (disposed)
                return;
            disposed = true;
            lifetime.Cancel();
            socket.Dispose();
            http.Dispose();
            lifetime.Dispose();
        }
    }
}
