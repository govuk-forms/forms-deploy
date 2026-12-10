variable "connection_arn" {
  type        = string
  description = "The ARN of the GitHub connection"
}

variable "repositories" {
  type        = list(string)
  description = "The repositories, as owner/name, that the role may fetch through the connection"

  validation {
    condition     = length(var.repositories) > 0
    error_message = "Give at least one repository, or the role gets no access."
  }
}
