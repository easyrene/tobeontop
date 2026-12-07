using System.ComponentModel.DataAnnotations;
using System.ComponentModel.DataAnnotations.Schema;
using TBOT.Domain.Users;

namespace TBOT.Domain.Peaks;

public sealed class PeakEntry
{
    [Key]
    public Guid Id { get; set; }
    [Required, MaxLength(200)]
    public string Name { get; set; } = string.Empty;
    [MaxLength(4000)]
    public string TextEntry { get; set; } = string.Empty;

    public DateTime Date { get; set; }
    public byte[] Image { get; set; } = [];

    public Guid? UserId { get; set; }

    [ForeignKey(nameof(UserId))]
    public User? User { get; set; }

}
