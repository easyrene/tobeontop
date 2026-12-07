namespace TBOT.Domain.Peaks;

public interface IPeakStore
{
    Task<IReadOnlyCollection<PeakEntry>> GetAllAsync(CancellationToken cancellationToken = default);
    Task<PeakEntry?> GetByIdAsync(Guid id, CancellationToken cancellationToken = default);
    Task<PeakEntry> CreateAsync(PeakEntry peakEntry, CancellationToken cancellationToken = default);
    Task<PeakEntry?> UpdateAsync(PeakEntry peakEntry, CancellationToken cancellationToken = default);
    Task<bool> DeleteAsync(Guid id, CancellationToken cancellationToken = default);
}
