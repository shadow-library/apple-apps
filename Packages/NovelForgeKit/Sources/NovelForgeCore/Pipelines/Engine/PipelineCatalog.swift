enum PipelineCatalog {
  static func definition(for kind: NovelJobKind) -> NovelPipelineDefinition {
    switch kind {
    case .generate: GenerationPipeline.definition
    case .plan: PlanPipeline.definition
    case .review: ReviewPipeline.definition
    case .finalizeReview: FinalizeReviewPipeline.definition
    case .canonRefresh: RefreshPipeline.definition
    }
  }
}
