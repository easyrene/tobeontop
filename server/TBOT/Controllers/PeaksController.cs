using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using TBOT.Contracts;
using TBOT.Domain.Peaks;

namespace TBOT.Controllers;

[ApiController]
[Route("api/[controller]")]
public class PeaksController(IPeakStore peakStore, IConfiguration configuration) : ControllerBase
{
    [HttpGet]
    [AllowAnonymous]
    public async Task<IActionResult> GetAll(CancellationToken cancellationToken)
    {
        var peaks = await peakStore.GetAllAsync(cancellationToken);
        return Ok(peaks);
    }

    [HttpGet("{id:long}")]
    [AllowAnonymous]
    public async Task<IActionResult> GetById(long id, CancellationToken cancellationToken)
    {
        var peak = await peakStore.GetByIdAsync(id, cancellationToken);
        return peak is null
            ? NotFound(new { error = "peak_not_found" })
            : Ok(peak);
    }

    [HttpGet("entries")]
    [AllowAnonymous]
    public async Task<IActionResult> GetEntries(
        [FromQuery] int? count,
        [FromQuery] DateTime? from,
        [FromQuery] DateTime? to,
        CancellationToken cancellationToken)
    {
        var configuredMaximum = configuration.GetValue<int?>("Peaks:MaxEntries") ?? 10;
        if (configuredMaximum <= 0)
        {
            configuredMaximum = 10;
        }

        if (from.HasValue != to.HasValue)
        {
            return BadRequest(new { error = "from_and_to_must_be_provided_together" });
        }

        if (from.HasValue && to.HasValue)
        {
            var fromDate = from.Value.Date;
            var toDate = to.Value.Date;
            if (toDate < fromDate)
            {
                return BadRequest(new { error = "to_must_not_be_before_from" });
            }

            if ((toDate - fromDate).TotalDays >= 2)
            {
                return BadRequest(new { error = "date_range_must_not_exceed_two_days" });
            }

            var entries = await peakStore.GetEntriesAsync(
                null,
                fromDate,
                toDate.AddDays(1),
                cancellationToken);
            return Ok(entries.Select(ToDto));
        }

        if (count.HasValue && count.Value <= 0)
        {
            return BadRequest(new { error = "count_must_be_greater_than_zero" });
        }

        var requestedCount = count ?? configuredMaximum;
        var limitedCount = Math.Min(requestedCount, configuredMaximum);
        var result = await peakStore.GetEntriesAsync(
            limitedCount,
            null,
            null,
            cancellationToken);
        return Ok(result.Select(ToDto));
    }

    [HttpGet("entries/mine")]
    [Authorize]
    public async Task<IActionResult> GetMyEntries(
        [FromQuery] int? count,
        CancellationToken cancellationToken)
    {
        if (!TryGetCurrentUserId(out var userId))
        {
            return Unauthorized(new { error = "invalid_token_subject" });
        }

        if (count.HasValue && count.Value <= 0)
        {
            return BadRequest(new { error = "count_must_be_greater_than_zero" });
        }

        var entries = await peakStore.GetEntriesByUserAsync(
            userId,
            count,
            cancellationToken);
        return Ok(entries.Select(ToDto));
    }

    [HttpGet("entries/current")]
    [AllowAnonymous]
    public async Task<IActionResult> GetCurrentEntries(CancellationToken cancellationToken)
    {
        var today = DateTime.UtcNow.Date;
        var entries = await peakStore.GetEntriesAsync(
            null,
            today,
            today.AddDays(1),
            cancellationToken);
        return Ok(entries.Select(ToDto));
    }

    [HttpPost]
    [Authorize]
    public async Task<IActionResult> Create(
        [FromBody] CreatePeakRequest request,
        CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(request.Name) ||
            string.IsNullOrWhiteSpace(request.TextEntry))
        {
            return BadRequest(new { error = "name_and_textentry_required" });
        }

        if (!TryGetCurrentUserId(out var userId))
        {
            return Unauthorized(new { error = "invalid_token_subject" });
        }

        var peak = await peakStore.CreateAsync(new PeakEntry
        {
            Name = request.Name.Trim(),
            TextEntry = request.TextEntry.Trim(),
            Date = DateTime.UtcNow,
            UserId = userId
        }, cancellationToken);

        return Created($"/api/peaks/{peak.Id}", ToDto(peak));
    }

    [HttpPost("from-entries")]
    [AllowAnonymous]
    public async Task<IActionResult> CreateFromEntries(
        [FromBody] CreatePeakFromEntriesRequest request,
        CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(request.Name) ||
            request.PeakEntryIds is null ||
            request.PeakEntryIds.Count == 0)
        {
            return BadRequest(new { error = "name_and_peak_entry_ids_required" });
        }

        var entryIds = request.PeakEntryIds.Distinct().ToArray();
        if (entryIds.Any(id => id <= 0))
        {
            return BadRequest(new { error = "invalid_peak_entry_id" });
        }

        var peakEntries = await peakStore.GetByIdsAsync(entryIds, cancellationToken);
        if (peakEntries.Count != entryIds.Length)
        {
            var foundIds = peakEntries.Select(entry => entry.Id).ToHashSet();
            return NotFound(new
            {
                error = "peak_entry_not_found",
                missingPeakEntryIds = entryIds.Where(id => !foundIds.Contains(id))
            });
        }

        return Ok(new Peak
        {
            Id = Guid.NewGuid(),
            Name = request.Name.Trim(),
            Longitude = request.Longitude,
            Latitude = request.Latitude,
            Altitude = request.Altitude,
            PeakEntries = peakEntries.ToList()
        });
    }

    [HttpPut("{id:long}")]
    [Authorize]
    public async Task<IActionResult> Update(
        long id,
        [FromBody] UpdatePeakRequest request,
        CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(request.Name) ||
            string.IsNullOrWhiteSpace(request.TextEntry))
        {
            return BadRequest(new { error = "name_and_textentry_required" });
        }

        if (!await IsOwnerAsync(id, cancellationToken))
        {
            return NotFound(new { error = "peak_entry_not_found" });
        }

        var updated = await peakStore.UpdateAsync(new PeakEntry
        {
            Id = id,
            Name = request.Name.Trim(),
            TextEntry = request.TextEntry.Trim()
        }, cancellationToken);

        return updated is null
            ? NotFound(new { error = "peak_entry_not_found" })
            : Ok(ToDto(updated));
    }

    [HttpDelete("{id:long}")]
    [Authorize]
    public async Task<IActionResult> Delete(long id, CancellationToken cancellationToken)
    {
        if (!await IsOwnerAsync(id, cancellationToken))
        {
            return NotFound(new { error = "peak_entry_not_found" });
        }

        var deleted = await peakStore.DeleteAsync(id, cancellationToken);
        return deleted
            ? NoContent()
            : NotFound(new { error = "peak_entry_not_found" });
    }

    private async Task<bool> IsOwnerAsync(long id, CancellationToken cancellationToken)
    {
        if (!TryGetCurrentUserId(out var userId)) return false;
        var entry = await peakStore.GetByIdAsync(id, cancellationToken);
        return entry?.UserId == userId;
    }

    private bool TryGetCurrentUserId(out Guid userId)
    {
        var subject = User.FindFirstValue("sub") ??
                      User.FindFirstValue(ClaimTypes.NameIdentifier);
        return Guid.TryParse(subject, out userId);
    }

    private static PeakEntryDto ToDto(PeakEntry entry) => new()
    {
        Id = entry.Id,
        Name = entry.Name,
        TextEntry = entry.TextEntry,
        Date = entry.Date,
        Image = entry.Image
    };
}

public sealed class CreatePeakRequest
{
    public string Name { get; set; } = string.Empty;
    public string TextEntry { get; set; } = string.Empty;
}

public sealed class UpdatePeakRequest
{
    public string Name { get; set; } = string.Empty;
    public string TextEntry { get; set; } = string.Empty;
}

public sealed class CreatePeakFromEntriesRequest
{
    public string Name { get; set; } = string.Empty;
    public double Longitude { get; set; }
    public double Latitude { get; set; }
    public double Altitude { get; set; }
    public List<long> PeakEntryIds { get; set; } = [];
}

public sealed class PeakEntryDto
{
    public long Id { get; set; }
    public string Name { get; set; } = string.Empty;
    public string TextEntry { get; set; } = string.Empty;
    public DateTime Date { get; set; }
    public byte[] Image { get; set; } = [];
}
