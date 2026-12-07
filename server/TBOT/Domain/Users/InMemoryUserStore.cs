using System.Collections.Concurrent;

namespace TBOT.Domain.Users;

public sealed class InMemoryUserStore : IUserStore
{
    private readonly ConcurrentDictionary<Guid, User> _users = new();

    public Task<User?> GetByUsernameAsync(string username, CancellationToken cancellationToken = default)
    {
        var user = _users.Values.FirstOrDefault(x => string.Equals(x.Username, username, StringComparison.OrdinalIgnoreCase));
        return Task.FromResult(user);
    }

    public Task<User?> GetByEmailAsync(string email, CancellationToken cancellationToken = default)
    {
        var user = _users.Values.FirstOrDefault(x => string.Equals(x.Email, email, StringComparison.OrdinalIgnoreCase));
        return Task.FromResult(user);
    }

    public Task CreateAsync(User user, CancellationToken cancellationToken = default)
    {
        _users[user.Id] = user;
        return Task.CompletedTask;
    }

    public Task<bool> DeleteAsync(Guid id, CancellationToken cancellationToken = default)
    {
        var removed = _users.TryRemove(id, out _);
        return Task.FromResult(removed);
    }

    public Task<IReadOnlyCollection<User>> GetAllAsync(CancellationToken cancellationToken = default)
    {
        return Task.FromResult<IReadOnlyCollection<User>>(_users.Values.ToArray());
    }

    public Task<bool> UpdateAsync(User user, CancellationToken cancellationToken = default)
    {
        if (!_users.ContainsKey(user.Id))
        {
            return Task.FromResult(false);
        }

        _users[user.Id] = user;
        return Task.FromResult(true);
    }

    public Task<bool> SetBlockedAsync(Guid id, bool isBlocked, CancellationToken cancellationToken = default)
    {
        if (!_users.TryGetValue(id, out var user))
        {
            return Task.FromResult(false);
        }

        user.IsBlocked = isBlocked;
        return Task.FromResult(true);
    }
}
