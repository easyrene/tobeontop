namespace TBOT.Auth;

public interface IIdentityServerTokenClient
{
    Task<TokenResult> RequestTokenAsync(string username, string password, CancellationToken cancellationToken = default);
    Task<TokenResult> RefreshTokenAsync(string refreshToken, CancellationToken cancellationToken = default);
}

public sealed class TokenResult
{
    public bool IsSuccess { get; init; }
    public string? AccessToken { get; init; }
    public string? RefreshToken { get; init; }
    public string? TokenType { get; init; }
    public int ExpiresIn { get; init; }
    public string? Scope { get; init; }
    public string? Error { get; init; }
    public string? ErrorDescription { get; init; }
}
