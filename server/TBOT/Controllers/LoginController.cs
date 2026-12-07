using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Mvc;
using TBOT.Auth;
using TBOT.Domain.Users;

namespace TBOT.Controllers;

[ApiController]
[Route("api/[controller]")]
public class LoginController(
    IUserStore userStore,
    IPasswordHasher<User> passwordHasher,
    IIdentityServerTokenClient tokenClient) : ControllerBase
{
    [HttpPost]
    public async Task<IActionResult> Login([FromBody] LoginRequest request, CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(request.Username) || string.IsNullOrWhiteSpace(request.Password))
        {
            return BadRequest(new { error = "username_and_password_required" });
        }

        var user = await userStore.GetByUsernameAsync(request.Username, cancellationToken);
        if (user is null || user.IsBlocked || passwordHasher.VerifyHashedPassword(user, user.PasswordHash, request.Password) == PasswordVerificationResult.Failed)
        {
            return Unauthorized(new { error = "invalid_credentials" });
        }

        var tokenResult = await tokenClient.RequestTokenAsync(user.Username, request.Password, cancellationToken);

        if (!tokenResult.IsSuccess)
        {
            return Unauthorized(new
            {
                error = tokenResult.Error ?? "invalid_credentials",
                error_description = tokenResult.ErrorDescription
            });
        }

        return Ok(new
        {
            access_token = tokenResult.AccessToken,
            refresh_token = tokenResult.RefreshToken,
            token_type = tokenResult.TokenType,
            expires_in = tokenResult.ExpiresIn,
            scope = tokenResult.Scope
        });
    }

    [HttpPost("refresh")]
    public async Task<IActionResult> Refresh([FromBody] RefreshTokenRequest request, CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(request.RefreshToken))
        {
            return BadRequest(new { error = "refresh_token_required" });
        }

        var tokenResult = await tokenClient.RefreshTokenAsync(request.RefreshToken, cancellationToken);

        if (!tokenResult.IsSuccess)
        {
            return Unauthorized(new
            {
                error = tokenResult.Error ?? "invalid_grant",
                error_description = tokenResult.ErrorDescription
            });
        }

        return Ok(new
        {
            access_token = tokenResult.AccessToken,
            refresh_token = tokenResult.RefreshToken,
            token_type = tokenResult.TokenType,
            expires_in = tokenResult.ExpiresIn,
            scope = tokenResult.Scope
        });
    }
}

public sealed class LoginRequest
{
    public string Username { get; set; } = string.Empty;
    public string Password { get; set; } = string.Empty;
}

public sealed class RefreshTokenRequest
{
    public string RefreshToken { get; set; } = string.Empty;
}
