resource "vault_namespace" "handshake" {
  path = var.namespace
}

# The people, groups and tiers come from the one story file (config/story.json).
locals {
  story  = jsondecode(file("${path.module}/../../config/story.json"))
  people = keys(local.story.people)
  groups = keys(local.story.groups)
}
