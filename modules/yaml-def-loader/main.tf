# =============================================================================
# YAML DEFINITION LOADER MODULE - MAIN
# =============================================================================
# Loads YAML definition files from a directory, extracts names, applies
# templating with namespaced variables, and validates consistency.
# =============================================================================

# =============================================================================
# CIRRUS BUILTIN VARIABLES
# =============================================================================

locals {
  # cirrus-core deployment values passed as builtin template variables
  builtin_vars = var.cirrus_params
}


# =============================================================================
# FILE DISCOVERY
# =============================================================================

locals {
  # Find all definition.yaml files in the specified directory
  definition_files = (
    var.definitions_dir != null && var.definitions_dir != ""
    ? fileset(path.root, "${var.definitions_dir}/**/definition.yaml")
    : toset([])
  )

  # =============================================================================
  # VARIABLE EXTRACTION
  # =============================================================================

  # These top-level variables have special handling for templating.
  # The builtin key cannot be set by the user.
  # The shared key can optionally be set by the user.
  reserved_keys = ["builtin", "shared"]

  # =============================================================================
  # NAME EXTRACTION
  # =============================================================================
  # Extract canonical name from each definition file using regex.
  # This avoids collisions when directory names overlap across nested paths.
  # Constraint: the 'name' field must be a literal string, not templated; this is
  # because the name must be extracted before templating occurs.
  # Regex handles: name: foo, name: "foo", name: 'foo', name:foo
  # =============================================================================

  names_raw = {
    for def_path in local.definition_files :
    def_path => one(concat(
      # Match quoted names first: name: "foo" or name: 'foo'
      regexall("(?m)^name:\\s*[\"']([^\"']+)[\"']", file("${path.root}/${def_path}")),
      # Then match unquoted names: name: foo
      regexall("(?m)^name:\\s*([^\\s\"'#]+)", file("${path.root}/${def_path}"))
    ))
  }

  # Filter to only successfully extracted names
  names = {
    for def_path, match in local.names_raw :
    def_path => match[0]
    if match != null
  }

  # =============================================================================
  # TEMPLATING
  # =============================================================================
  # Template each definition with namespaced variables:
  #   builtin.*  - Builtin vars (e.g., SSM parameters)
  #   shared.*   - Cross-definition user vars
  #   <name>.*   - Per-definition user vars
  # =============================================================================

  # Join resolved builtin vars with user vars
  vars_all = merge(
    { builtin = local.builtin_vars },
    var.definitions_variables
  )

  # Template all discovered definitions
  definitions = {
    for def_path, name in local.names :
    name => yamldecode(templatefile(
      "${path.root}/${def_path}",
      local.vars_all
    ))
  }

  # =============================================================================
  # VALIDATION
  # =============================================================================

  # Validate: name field must exist and be extractable
  name_extraction_failures = [
    for def_path in local.definition_files :
    "failed to extract name from '${def_path}'"
    if !contains(keys(local.names), def_path)
  ]

  # Validate: name field cannot contain template syntax
  templated_name_violations = [
    for def_path, name in local.names :
    "${def_path}: name contains template syntax '${name}' (name field cannot be templated)"
    if can(regex("\\$\\{", name))
  ]

  # Validate: names cannot be reserved keys (check ALL extracted names, not just processed)
  reserved_key_violations = [
    for name in values(local.names) :
    "'${name}': name is a reserved key and cannot be used"
    if contains(local.reserved_keys, name)
  ]

  # Combine all validation errors
  validation_errors = concat(
    local.name_extraction_failures,
    local.templated_name_violations,
    local.reserved_key_violations
  )
}

resource "terraform_data" "definitions_are_valid" {
  count = length(local.validation_errors) > 0 ? 1 : 0

  lifecycle {
    precondition {
      condition     = length(local.validation_errors) == 0
      error_message = join("\n", local.validation_errors)
    }
  }
}
