output "repositories" {
  description = "Repositories on the paved road."
  value       = { for name, m in module.repository : name => m.url }
}

output "template_repository" {
  value = github_repository.template.html_url
}

output "teams" {
  value = { for name, t in github_team.this : name => t.slug }
}
