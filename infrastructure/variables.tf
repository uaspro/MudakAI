variable "kubernetes_context" {
  description = "Kubernetes context to use"
  type        = string
  default     = "t3-k3s"
}

variable "dapr_version" {
  description = "Dapr Helm chart version"
  type        = string
  default     = "1.14.5"
}

variable "namespace" {
  description = "Kubernetes namespace"
  type        = string
  default     = "mudakai"
}

# Image versions (YYYYMMDD.N-sha7): the Pi Ops run version, or deploy.ps1's for a hand deployment.
# No defaults, so a plan without a version fails instead of deploying an old image.
variable "tts_api_image_tag" {
  description = "Version of the mudakai-tts-api image to run."
  type        = string
}

variable "tts_functions_image_tag" {
  description = "Version of the mudakai-tts-functions image to run."
  type        = string
}

variable "voice_functions_image_tag" {
  description = "Version of the mudakai-voice-functions image to run."
  type        = string
}

variable "chat_image_tag" {
  description = "Version of the mudakai-chat image to run."
  type        = string
}

