using System.Net.Http.Headers;
using System.Text.Json;
using Microsoft.Extensions.Options;

namespace TBOT.Auth;

public class IdentityServerTokenClient(HttpClient httpClient, IOptions<IdentityServerOptions> options) : IIdentityServerTokenClient
{
    private readonly HttpClient _httpClient = httpClient;
    private readonly IdentityServerOptions _options = options.Value;

    public async Task<TokenResult> RequestTokenAsync(string username, string password, CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(_options.Authority))
        {
            return new TokenResult
            {
                IsSuccess = false,
                Error = "configuration_error",
                ErrorDescription = "IdentityServer:Authority ist nicht konfiguriert."
            };
        }

        var tokenEndpoint = $"{_options.Authority.TrimEnd('/')}/connect/token";

        using var request = new HttpRequestMessage(HttpMethod.Post, tokenEndpoint)
        {
            Content = new FormUrlEncodedContent(new Dictionary<string, string>
            {
                ["grant_type"] = "password",
                ["username"] = username,
                ["password"] = password,
                ["client_id"] = _options.ClientId,
                ["scope"] = _options.Scope
            })
        };

        return await SendTokenRequestAsync(request, cancellationToken);
    }

    public async Task<TokenResult> RefreshTokenAsync(string refreshToken, CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(_options.Authority))
        {
            return new TokenResult
            {
                IsSuccess = false,
                Error = "configuration_error",
                ErrorDescription = "IdentityServer:Authority ist nicht konfiguriert."
            };
        }

        var tokenEndpoint = $"{_options.Authority.TrimEnd('/')}/connect/token";
        using var request = new HttpRequestMessage(HttpMethod.Post, tokenEndpoint)
        {
            Content = new FormUrlEncodedContent(new Dictionary<string, string>
            {
                ["grant_type"] = "refresh_token",
                ["refresh_token"] = refreshToken,
                ["client_id"] = _options.ClientId
            })
        };

        return await SendTokenRequestAsync(request, cancellationToken);
    }

    private async Task<TokenResult> SendTokenRequestAsync(HttpRequestMessage request, CancellationToken cancellationToken)
    {

        if (!string.IsNullOrWhiteSpace(_options.ClientSecret))
        {
            var credentials = Convert.ToBase64String(System.Text.Encoding.UTF8.GetBytes($"{_options.ClientId}:{_options.ClientSecret}"));
            request.Headers.Authorization = new AuthenticationHeaderValue("Basic", credentials);
        }

        using var response = await _httpClient.SendAsync(request, cancellationToken);
        var responseContent = await response.Content.ReadAsStringAsync(cancellationToken);

        var payload = JsonSerializer.Deserialize<TokenResponsePayload>(responseContent, new JsonSerializerOptions
        {
            PropertyNameCaseInsensitive = true
        });

        if (payload is null)
        {
            return new TokenResult
            {
                IsSuccess = false,
                Error = "invalid_response",
                ErrorDescription = "IdentityServer-Antwort konnte nicht gelesen werden."
            };
        }

        return new TokenResult
        {
            IsSuccess = response.IsSuccessStatusCode && !string.IsNullOrWhiteSpace(payload.Access_Token),
            AccessToken = payload.Access_Token,
            RefreshToken = payload.Refresh_Token,
            TokenType = payload.TokenType,
            ExpiresIn = payload.ExpiresIn,
            Scope = payload.Scope,
            Error = payload.Error,
            ErrorDescription = payload.ErrorDescription
        };
    }

    private sealed class TokenResponsePayload
    {
        public string? Access_Token { get; set; }
        public string? Refresh_Token { get; set; }
        public string? TokenType { get; set; }
        public int ExpiresIn { get; set; }
        public string? Scope { get; set; }
        public string? Error { get; set; }
        public string? ErrorDescription { get; set; }
    }
}
