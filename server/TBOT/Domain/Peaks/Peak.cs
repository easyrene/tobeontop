using System.ComponentModel.DataAnnotations;
using System.ComponentModel.DataAnnotations.Schema;

namespace TBOT.Domain.Peaks
{
    [NotMapped]
    public class Peak
    {
        [Key]
        int Id { get; set; }
        List<PeakEntry> PeakEntries { get; set; }
    }
}
