import SwiftUI

struct DeploymentsView: View {
    @EnvironmentObject var app: AppState
    @State private var showingAddPipelineSheet = false
    @State private var newPipelineName = ""
    @State private var newProjectPath = "/var/www/my-app"
    @State private var newGitBranch = "main"
    @State private var newDeployScript = "git pull origin main && npm install && pm2 reload all"

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.triangle.pull")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(app.accent)
                        Text("Deployments & Webhooks")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(STT.zinc100)
                    }
                    Text("Automated Git deployments, auto-build hooks & deployment execution history")
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                }
                Spacer()
                STTButton(title: "New Deployment Pipeline", symbol: "plus", kind: .primary) {
                    showingAddPipelineSheet = true
                }
            }
            .padding(16)
            .background(STT.card)
            .overlay(alignment: .bottom) { STT.border.frame(height: 1) }

            ScrollView {
                VStack(spacing: 16) {
                    // Deployment Pipelines Section
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Image(systemName: "play.circle.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(STT.cyan)
                            Text("Configured Deployment Pipelines")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(STT.zinc200)
                            Spacer()
                        }

                        if app.deploymentPipelines.isEmpty {
                            VStack(spacing: 8) {
                                Text("No deployment pipelines configured yet.")
                                    .font(STT.monoXs)
                                    .foregroundStyle(STT.zinc500)
                                STTButton(title: "Create Sample Pipeline", symbol: "wrench.and.screwdriver", kind: .normal) {
                                    app.deploymentPipelines.append(
                                        DeploymentPipeline(name: "Production Node API", projectPath: app.projectsRoot + "/api-server", gitBranch: "main", deployScript: "git pull origin main && npm install && pm2 reload api-server")
                                    )
                                }
                            }
                            .padding(20)
                            .frame(maxWidth: .infinity)
                        } else {
                            VStack(spacing: 10) {
                                ForEach(app.deploymentPipelines) { pipeline in
                                    PipelineCardView(pipeline: pipeline)
                                }
                            }
                        }
                    }
                    .padding(16)
                    .background(STT.card)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))

                    // Deployment History Log Section
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(STT.amber)
                            Text("Deployment Activity & Logs")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(STT.zinc200)
                            Spacer()
                        }

                        if app.deploymentRecords.isEmpty {
                            Text("No deployment runs executed in this session.")
                                .font(STT.monoXs)
                                .foregroundStyle(STT.zinc500)
                                .padding(16)
                        } else {
                            VStack(spacing: 8) {
                                ForEach(app.deploymentRecords) { record in
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            Circle()
                                                .fill(record.status == "success" ? STT.emerald : STT.red)
                                                .frame(width: 8, height: 8)
                                            Text(record.pipelineName)
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(STT.zinc100)
                                            Spacer()
                                            Text(record.status.uppercased())
                                                .font(STT.monoXs)
                                                .fontWeight(.bold)
                                                .foregroundStyle(record.status == "success" ? STT.emerald : STT.red)
                                            Text("\(record.durationSeconds)s")
                                                .font(STT.monoXs)
                                                .foregroundStyle(STT.zinc500)
                                        }
                                        HStack(spacing: 8) {
                                            Text("SHA: \(record.commitSHA)")
                                                .font(STT.monoXs)
                                                .foregroundStyle(STT.cyan)
                                            Text("· \(record.commitMessage)")
                                                .font(STT.monoXs)
                                                .foregroundStyle(STT.zinc400)
                                                .lineLimit(1)
                                        }
                                        if !record.logOutput.isEmpty {
                                            Text(record.logOutput)
                                                .font(STT.monoXs)
                                                .foregroundStyle(STT.zinc400)
                                                .padding(8)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .background(STT.bg)
                                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                        }
                                    }
                                    .padding(12)
                                    .background(STT.bg)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
                                }
                            }
                        }
                    }
                    .padding(16)
                    .background(STT.card)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
                }
                .padding(16)
            }
        }
        .sheet(isPresented: $showingAddPipelineSheet) {
            VStack(alignment: .leading, spacing: 14) {
                Text("New Deployment Pipeline")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(STT.zinc100)
                STTField(label: "Pipeline Name", text: $newPipelineName, placeholder: "e.g., Node Backend")
                STTField(label: "Project Path", text: $newProjectPath, placeholder: "/var/www/my-app")
                STTField(label: "Git Branch", text: $newGitBranch, placeholder: "main")
                STTField(label: "Deploy Script", text: $newDeployScript, placeholder: "git pull origin main && npm install && pm2 reload all")
                HStack {
                    Spacer()
                    STTButton(title: "Cancel", kind: .ghost) { showingAddPipelineSheet = false }
                    STTButton(title: "Save Pipeline", kind: .primary) {
                        guard !newPipelineName.isEmpty && !newProjectPath.isEmpty else { return }
                        app.deploymentPipelines.append(DeploymentPipeline(name: newPipelineName, projectPath: newProjectPath, gitBranch: newGitBranch, deployScript: newDeployScript))
                        newPipelineName = ""
                        showingAddPipelineSheet = false
                    }
                }
            }
            .padding(20)
            .frame(width: 440)
            .background(STT.card)
        }
    }
}

struct PipelineCardView: View {
    @EnvironmentObject var app: AppState
    var pipeline: DeploymentPipeline

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(pipeline.name)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(STT.zinc100)
                        Text(pipeline.gitBranch)
                            .font(STT.monoXs)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(STT.violet.opacity(0.2))
                            .foregroundStyle(STT.violet)
                            .clipShape(Capsule())
                    }
                    Text(pipeline.projectPath)
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                }
                Spacer()
                STTButton(title: "Deploy Now", symbol: "play.fill", kind: .primary, loading: app.isDeploying) {
                    Task { await app.runDeploymentPipeline(pipeline) }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Webhook Secret Token:")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc500)
                Text(pipeline.webhookSecret)
                    .font(STT.monoXs)
                    .foregroundStyle(STT.cyan)
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(STT.bg)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
        }
        .padding(12)
        .background(STT.bg)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.border, lineWidth: 1))
    }
}
