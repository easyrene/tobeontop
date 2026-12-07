using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using TBOT.Domain.Peaks;

namespace TBOT.Controllers;

[ApiController]
[Route("api/[controller]")]
public class PeaksController(IPeakStore peakStore) : ControllerBase
{
    [HttpGet]
    [AllowAnonymous]
    public async Task<IActionResult> GetAll(CancellationToken cancellationToken)
    {
        var peaks = await peakStore.GetAllAsync(cancellationToken);
        return Ok(peaks);
    }

    [HttpGet("{id:guid}")]
    [AllowAnonymous]
    public async Task<IActionResult> GetById(Guid id, CancellationToken cancellationToken)
    {
        var peak = await peakStore.GetByIdAsync(id, cancellationToken);
        if (peak is null)
        {
            return NotFound(new { error = "peak_not_found" });
        }

        return Ok(peak);
    }

    [HttpPost]
    [AllowAnonymous]
    public async Task<IActionResult> Create([FromBody] CreatePeakRequest request, CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(request.Name) || string.IsNullOrWhiteSpace(request.TextEntry))
        {
            return BadRequest(new { error = "name_and_textentry_required" });
        }

        var peak = new PeakEntry
        {
            Id = Guid.NewGuid(),
            Name = request.Name,
            TextEntry = request.TextEntry
        };

        await peakStore.CreateAsync(peak, cancellationToken);
        return Created($"/api/peaks/{peak.Id}", peak);
    }

    [HttpPut("{id:guid}")]
    [Authorize]
    public async Task<IActionResult> Update(Guid id, [FromBody] UpdatePeakRequest request, CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(request.Name) || string.IsNullOrWhiteSpace(request.TextEntry))
        {
            return BadRequest(new { error = "name_and_textentry_required" });
        }

        var peak = new PeakEntry
        {
            Id = id,
            Name = request.Name,
            TextEntry = request.TextEntry
        };

        var updated = await peakStore.UpdateAsync(peak, cancellationToken);
        if (updated is null)
        {
            return NotFound(new { error = "peak_not_found" });
        }

        return Ok(updated);
    }

    [HttpDelete("{id:guid}")]
    [Authorize]
    public async Task<IActionResult> Delete(Guid id, CancellationToken cancellationToken)
    {
        var deleted = await peakStore.DeleteAsync(id, cancellationToken);
        if (!deleted)
        {
            return NotFound(new { error = "peak_not_found" });
        }

        return NoContent();
    }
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
