using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.EntityFrameworkCore;
using Microsoft.OpenApi;
using TBOT.Auth;
using TBOT.Database;
using TBOT.Domain.Peaks;
using TBOT.Domain.Tracks;
using TBOT.Domain.Users;
using TBOT.Infrastructure;

namespace TBOT
{
    public class Program
    {
        public static void Main(string[] args)
        {
            var builder = WebApplication.CreateBuilder(args);

            // Add services to the container.

            builder.Services.AddControllers();
            builder.Services.AddCors(options => options.AddPolicy("AdminFrontend", policy =>
                policy.WithOrigins("http://localhost:3000")
                    .AllowAnyHeader()
                    .AllowAnyMethod()));
            builder.Services.AddAuthorization(options =>
            {
                options.AddPolicy("AdminOnly", policy => policy.RequireClaim("role", "admin"));
            });
            var mongoConnectionString = builder.Configuration.GetConnectionString("MongoDb")
                ?? throw new InvalidOperationException("Die MongoDB-Verbindungszeichenfolge 'ConnectionStrings:MongoDb' fehlt.");
            var mongoDatabaseName = builder.Configuration["MongoDb:DatabaseName"] ?? "tbot";
            builder.Services.AddDbContext<MongoDbContext>(options =>
                options.UseMongoDB(mongoConnectionString, mongoDatabaseName));

            builder.Services.Configure<IdentityServerOptions>(builder.Configuration.GetSection("IdentityServer"));
            var identityServerSection = builder.Configuration.GetSection("IdentityServer");
            var authority = identityServerSection["Authority"] ?? string.Empty;
            var audience = identityServerSection["Audience"] ?? "api";

            builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
                .AddJwtBearer(options =>
                {
                    options.Authority = authority;
                    options.Audience = audience;
                    options.RequireHttpsMetadata = true;
                });

            builder.Services.AddHttpClient<IIdentityServerTokenClient, IdentityServerTokenClient>();
            builder.Services.AddScoped<IUserStore, MongoUserStore>();
            builder.Services.AddScoped<IPeakStore, MongoPeakStore>();
            builder.Services.AddScoped<ITrackStore, MongoTrackStore>();
            builder.Services.AddScoped<Microsoft.AspNetCore.Identity.IPasswordHasher<User>, Microsoft.AspNetCore.Identity.PasswordHasher<User>>();
            // Learn more about configuring OpenAPI at https://aka.ms/aspnet/openapi
            builder.Services.AddOpenApi();
            builder.Services.AddEndpointsApiExplorer();
            builder.Services.AddSwaggerGen(options =>
            {
                options.SwaggerDoc("v1", new OpenApiInfo
                {
                    Title = "TBOT API",
                    Version = "v1"
                });

                var securityScheme = new OpenApiSecurityScheme
                {
                    Name = "Authorization",
                    Type = SecuritySchemeType.Http,
                    Scheme = "bearer",
                    BearerFormat = "JWT",
                    In = ParameterLocation.Header,
                    Description = "JWT im Format: Bearer {token}"
                };

                options.AddSecurityDefinition("Bearer", securityScheme);

            });

            var app = builder.Build();

            // Configure the HTTP request pipeline.
            if (app.Environment.IsDevelopment())
            {
                app.MapOpenApi();
                app.UseSwagger();
                app.UseSwaggerUI();
            }

            app.UseHttpsRedirection();
            app.UseCors("AdminFrontend");

            app.UseAuthentication();
            app.UseAuthorization();


            app.MapControllers();

            app.Run();
        }
    }
}
